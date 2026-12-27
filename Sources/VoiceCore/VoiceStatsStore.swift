import Foundation
import Combine

struct VoiceDayRecord: Identifiable, Equatable, Sendable {
    var id: String { date }
    let date: String
    let chars: Int
    let utterances: Int
}

struct VoiceStatsSummary: Equatable, Sendable {
    let todayChars: Int
    let todayUtterances: Int
    let last7DaysChars: Int
    let last30DaysChars: Int
    let totalChars: Int
    let totalUtterances: Int
    let activeDays: Int
    let currentStreakDays: Int
    let dailyRecords: [VoiceDayRecord]

    static let empty = VoiceStatsSummary(
        todayChars: 0,
        todayUtterances: 0,
        last7DaysChars: 0,
        last30DaysChars: 0,
        totalChars: 0,
        totalUtterances: 0,
        activeDays: 0,
        currentStreakDays: 0,
        dailyRecords: []
    )
}

/// Shared voice character statistics store across both `Ji8-Input` and standalone `Ji8-Voice`.
/// - All disk/iCloud `NSFileCoordinator` I/O runs asynchronously off the main thread so cold launch never stutters.
/// - Writes strictly to its own `voice_<device_id>_<source>.tsv` file (`date\tchars\tutterances`) to eliminate
///   cross-device and cross-edition write conflicts.
@MainActor
final class VoiceStatsStore: ObservableObject {
    static let shared = VoiceStatsStore()

    @Published private(set) var summary: VoiceStatsSummary = .empty

    private var refreshTask: Task<Void, Never>?

    private init() {
        // Never block main thread on iCloud Drive coordination during cold start.
        Task { @MainActor [weak self] in
            await self?.refreshAsync()
        }
    }

    var statsDirectoryURL: URL {
        VoiceHostConfig.sharedCloudDirectoryURL.appendingPathComponent("voice_stats", isDirectory: true)
    }

    var ownStatsFileURL: URL {
        let cfg = VoiceHostConfig.current
        let deviceID = Self.sanitizeFilenameComponent(cfg.deviceIdProvider())
        let source = Self.sanitizeFilenameComponent(cfg.sourceTag)
        return statsDirectoryURL.appendingPathComponent("voice_\(deviceID)_\(source).tsv")
    }

    /// Counts non-whitespace characters using Swift's grapheme cluster `String.count`,
    /// updates in-memory UI immediately, and persists atomically off the main thread.
    @discardableResult
    func recordUtterance(text: String) -> Int {
        let charCount = Self.countEffectiveCharacters(text)
        guard charCount > 0 else { return 0 }

        let todayKey = Self.makeDateFormatter().string(from: Date())
        let dir = statsDirectoryURL
        let fileURL = ownStatsFileURL

        // Optimistic immediate UI update without waiting for iCloud disk lock.
        applyOptimisticIncrement(todayKey: todayKey, chars: charCount)

        Task.detached(priority: .utility) { [weak self] in
            VoiceHostConfig.migrateLegacySharedDataIfNeeded(includeStandalonePrefs: false)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordError: NSError?
            coordinator.coordinate(writingItemAt: fileURL, options: .forMerging, error: &coordError) { url in
                var rows = Self.parseTSV(at: url)
                let prev = rows[todayKey] ?? (chars: 0, utterances: 0)
                rows[todayKey] = (chars: prev.chars + charCount, utterances: prev.utterances + 1)
                let content = Self.encodeTSV(rows)
                if let data = content.data(using: .utf8) {
                    try? data.write(to: url, options: .atomic)
                }
            }
            if let coordError {
                Ji8VoiceLog.write("stats.writeCoordError=\(coordError.localizedDescription)")
            }
            await self?.finishRecordUtterancePersistence(committedChars: charCount)
        }

        return charCount
    }

    private func finishRecordUtterancePersistence(committedChars: Int) async {
        await refreshAsync()
        VoiceHostConfig.current.onVoiceCharsCommitted?(committedChars)
    }

    /// Triggers a non-blocking background refresh of all `voice_*.tsv` files.
    func refresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            await self?.refreshAsync()
        }
    }

    /// Asynchronously reads and aggregates every `voice_*.tsv` across all devices and both editions.
    func refreshAsync() async {
        let dir = statsDirectoryURL
        let computed = await Task.detached(priority: .utility) { () -> VoiceStatsSummary in
            VoiceHostConfig.migrateLegacySharedDataIfNeeded(includeStandalonePrefs: false)
            return Self.loadAndAggregateOffMain(statsDir: dir)
        }.value

        if summary != computed {
            summary = computed
        }
    }

    private func applyOptimisticIncrement(todayKey: String, chars: Int) {
        var records = summary.dailyRecords
        if let idx = records.firstIndex(where: { $0.date == todayKey }) {
            let old = records[idx]
            records[idx] = VoiceDayRecord(date: old.date, chars: old.chars + chars, utterances: old.utterances + 1)
        } else {
            records.append(VoiceDayRecord(date: todayKey, chars: chars, utterances: 1))
            records.sort { $0.date < $1.date }
        }
        let addedNewDay = (summary.todayChars == 0)
        summary = VoiceStatsSummary(
            todayChars: summary.todayChars + chars,
            todayUtterances: summary.todayUtterances + 1,
            last7DaysChars: summary.last7DaysChars + chars,
            last30DaysChars: summary.last30DaysChars + chars,
            totalChars: summary.totalChars + chars,
            totalUtterances: summary.totalUtterances + 1,
            activeDays: summary.activeDays + (addedNewDay ? 1 : 0),
            currentStreakDays: max(1, summary.currentStreakDays + (addedNewDay && summary.currentStreakDays == 0 ? 1 : 0)),
            dailyRecords: records
        )
    }

    nonisolated private static func loadAndAggregateOffMain(statsDir dir: URL) -> VoiceStatsSummary {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return .empty
        }

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var merged: [String: (chars: Int, utterances: Int)] = [:]

        for url in urls where url.pathExtension.lowercased() == "tsv" && url.lastPathComponent.hasPrefix("voice_") {
            var readError: NSError?
            coordinator.coordinate(readingItemAt: url, options: [], error: &readError) { readURL in
                let parsed = Self.parseTSV(at: readURL)
                for (day, val) in parsed {
                    let prev = merged[day] ?? (chars: 0, utterances: 0)
                    merged[day] = (chars: prev.chars + val.chars, utterances: prev.utterances + val.utterances)
                }
            }
        }

        let sortedDays = merged.keys.sorted()
        let records = sortedDays.compactMap { day -> VoiceDayRecord? in
            guard let v = merged[day], v.chars > 0 || v.utterances > 0 else { return nil }
            return VoiceDayRecord(date: day, chars: v.chars, utterances: v.utterances)
        }

        let df = makeDateFormatter()
        let cal = Calendar(identifier: .gregorian)
        let now = Date()
        let todayKey = df.string(from: now)
        let todayVal = merged[todayKey] ?? (chars: 0, utterances: 0)

        let cutoff7 = df.string(from: cal.date(byAdding: .day, value: -6, to: now) ?? now)
        let cutoff30 = df.string(from: cal.date(byAdding: .day, value: -29, to: now) ?? now)

        var last7 = 0
        var last30 = 0
        var totalChars = 0
        var totalUtterances = 0

        for rec in records {
            totalChars += rec.chars
            totalUtterances += rec.utterances
            if rec.date >= cutoff7 { last7 += rec.chars }
            if rec.date >= cutoff30 { last30 += rec.chars }
        }

        var streak = 0
        let activeDaySet = Set(records.filter { $0.chars > 0 }.map(\.date))
        var cursor = now
        if !activeDaySet.contains(todayKey),
           let yesterday = cal.date(byAdding: .day, value: -1, to: now),
           activeDaySet.contains(df.string(from: yesterday)) {
            cursor = yesterday
        }
        while activeDaySet.contains(df.string(from: cursor)) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }

        return VoiceStatsSummary(
            todayChars: todayVal.chars,
            todayUtterances: todayVal.utterances,
            last7DaysChars: last7,
            last30DaysChars: last30,
            totalChars: totalChars,
            totalUtterances: totalUtterances,
            activeDays: activeDaySet.count,
            currentStreakDays: streak,
            dailyRecords: records
        )
    }

    nonisolated static func countEffectiveCharacters(_ text: String) -> Int {
        text.filter { !$0.isWhitespace && !$0.isNewline }.count
    }

    nonisolated private static func makeDateFormatter() -> DateFormatter {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }

    nonisolated private static func parseTSV(at url: URL) -> [String: (chars: Int, utterances: Int)] {
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var map: [String: (chars: Int, utterances: Int)] = [:]
        for line in raw.split(whereSeparator: \.isNewline) {
            let cols = line.split(separator: "\t")
            guard cols.count >= 2 else { continue }
            let day = String(cols[0]).trimmingCharacters(in: .whitespaces)
            guard day.count == 10,
                  let chars = Int(cols[1].trimmingCharacters(in: .whitespaces)),
                  chars >= 0 else { continue }
            let utterances = cols.count >= 3
                ? max(0, Int(cols[2].trimmingCharacters(in: .whitespaces)) ?? 0)
                : 0
            let prev = map[day] ?? (chars: 0, utterances: 0)
            map[day] = (chars: prev.chars + chars, utterances: prev.utterances + utterances)
        }
        return map
    }

    nonisolated private static func encodeTSV(_ rows: [String: (chars: Int, utterances: Int)]) -> String {
        rows.keys.sorted().compactMap { day -> String? in
            guard let val = rows[day], val.chars > 0 || val.utterances > 0 else { return nil }
            return "\(day)\t\(val.chars)\t\(val.utterances)"
        }.joined(separator: "\n") + (rows.isEmpty ? "" : "\n")
    }

    nonisolated private static func sanitizeFilenameComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
        return cleaned.isEmpty ? "default" : cleaned
    }
}
