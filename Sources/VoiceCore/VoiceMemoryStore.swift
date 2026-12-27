import Foundation
import AppKit
import ApplicationServices
import Combine

/// A single automatically learned correction entry ("wrong" -> "right").
struct MemoryCorrection: Codable, Equatable, Identifiable, Sendable {
    var wrong: String
    var right: String
    var count: Int
    var updatedAt: TimeInterval

    var id: String { "\(wrong)=>\(right)" }

    /// Multi-character terms activate immediately on first correction;
    /// single-character edits require 2 observations to prevent accidental over-replacement.
    var isActive: Bool {
        wrong.count >= 2 ? count >= 1 : count >= 2
    }
}

struct SyncedVoiceMemoryFile: Codable, Sendable {
    var version: Int
    var corrections: [MemoryCorrection]
    var deletedIds: [String: TimeInterval]?
}

struct SyncedPreferencesFile: Codable, Sendable {
    var version: Int
    var updatedAt: TimeInterval
    var keyboardEnabled: Bool
    var keyboardPreset: String
    var keyboardActionMode: String
    var customKeyCode: Int64
    var customKeyModifiersRaw: UInt64
    var customKeyIsModifierOnly: Bool
    var customKeyLabel: String
    var mouseEnabled: Bool
    var mouseButtonNumber: Int64
    var mouseShortPressAction: String
    var holdThreshold: Double
    var menuBarIconStyle: String
    var restoreClipboardAfterPaste: Bool?
}

/// Automatically learns user post-paste corrections and syncs non-sensitive memory across Macs via iCloud Drive.
/// - All disk & iCloud `NSFileCoordinator` reads/writes run off the main thread (zero cold-launch UI freeze).
/// - Uses 90-day `deletedIds` tombstones so deletions never resurrect across editions/Macs.
/// - Respects `VoiceHostConfig.current.syncStandalonePrefsCloud` so integrated `Ji8-Input` never touches
///   standalone `Ji8-Voice/preferences.json`.
/// - Pauses AX observation whenever `AXMarkedTextRange` has active IME composition to prevent learning Rime pinyin.
@MainActor
final class VoiceMemoryStore: ObservableObject {
    static let shared = VoiceMemoryStore()

    nonisolated private static let tombstoneRetentionSeconds: TimeInterval = 90 * 24 * 3600

    @Published private(set) var corrections: [MemoryCorrection] = []
    @Published private(set) var iCloudSyncActive: Bool = false
    @Published private(set) var lastLearnedSummary: String?

    var onMemoryChanged: (() -> Void)?

    private var deletedIds: [String: TimeInterval] = [:]
    private var recentUtterances: [(text: String, timestamp: Date)] = []
    private var observeTimer: Timer?
    private var observedElement: AXUIElement?
    private var observedInjectedText: String = ""
    private var observedBaselineValue: String = ""
    private var observedLastValue: String = ""
    private var observedLastValidNonEmptyValue: String = ""
    private var observedStableTicks: Int = 0
    private var observedTotalTicks: Int = 0
    private var observedRangeStart: Int = -1
    private var axEnhancedPIDs: Set<pid_t> = []
    private var loadTask: Task<Void, Never>?

    private init() {
        refreshSyncBackendStatus()
        // Never block main thread with synchronous iCloud coordination during startup.
        Task { @MainActor [weak self] in
            await self?.loadMemoryFromDiskAsync()
        }
    }

    var syncDirectoryURL: URL {
        VoiceHostConfig.sharedCloudDirectoryURL
    }

    var memoryFileURL: URL {
        syncDirectoryURL.appendingPathComponent("memory.json")
    }

    var syncedPreferencesURL: URL {
        syncDirectoryURL.appendingPathComponent("preferences.json")
    }

    func refreshSyncBackendStatus() {
        iCloudSyncActive = VoiceHostConfig.isICloudDriveAvailable
    }

    var activeCorrections: [MemoryCorrection] {
        corrections
            .filter(\.isActive)
            .sorted {
                if $0.wrong.count != $1.wrong.count {
                    return $0.wrong.count > $1.wrong.count
                }
                return $0.updatedAt > $1.updatedAt
            }
    }

    var preferredVocabulary: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in corrections.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            let term = item.right.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, !seen.contains(term) else { continue }
            seen.insert(term)
            result.append(term)
            if result.count >= 40 { break }
        }
        return result
    }

    var recentContextSnippets: [String] {
        let cutoff = Date().addingTimeInterval(-180)
        recentUtterances = recentUtterances.filter { $0.timestamp >= cutoff }
        return recentUtterances.suffix(2).map(\.text)
    }

    func recordFinalUtterance(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentUtterances.append((trimmed, Date()))
        if recentUtterances.count > 4 {
            recentUtterances.removeFirst(recentUtterances.count - 4)
        }
    }

    /// Applies deterministic locally learned replacements in microseconds using in-memory state,
    /// then schedules a background disk sync without blocking the paste path.
    func applyKnownCorrections(to text: String) -> String {
        let active = activeCorrections
        loadMemoryFromDisk()
        guard !active.isEmpty, !text.isEmpty else { return text }

        var output = text
        for entry in active {
            if output.contains(entry.wrong) {
                output = output.replacingOccurrences(of: entry.wrong, with: entry.right)
            }
        }
        return output
    }

    func forgetCorrection(_ item: MemoryCorrection) {
        let now = Date().timeIntervalSince1970
        deletedIds[item.id] = now
        corrections.removeAll { $0.id == item.id }
        saveMemoryToDisk()
        onMemoryChanged?()
    }

    func clearAllCorrections() {
        let now = Date().timeIntervalSince1970
        for item in corrections {
            deletedIds[item.id] = now
        }
        corrections.removeAll()
        lastLearnedSummary = nil
        saveMemoryToDisk()
        onMemoryChanged?()
    }

    /// Non-blocking trigger for background iCloud/disk memory refresh.
    func loadMemoryFromDisk() {
        loadTask?.cancel()
        loadTask = Task { @MainActor [weak self] in
            await self?.loadMemoryFromDiskAsync()
        }
    }

    func loadMemoryFromDiskAsync() async {
        refreshSyncBackendStatus()
        let url = memoryFileURL
        let decodedFile = await Task.detached(priority: .utility) { () -> SyncedVoiceMemoryFile? in
            VoiceHostConfig.migrateLegacySharedDataIfNeeded(includeStandalonePrefs: false)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            var decoded: SyncedVoiceMemoryFile?
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordError: NSError?
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
                if let data = try? Data(contentsOf: readURL) {
                    decoded = try? JSONDecoder().decode(SyncedVoiceMemoryFile.self, from: data)
                }
            }
            if let coordError {
                Ji8VoiceLog.write("memory.readCoordError=\(coordError.localizedDescription)")
            }
            return decoded
        }.value

        guard let file = decodedFile else { return }

        let merged = Self.mergeMemory(
            localCorrections: corrections,
            localDeleted: deletedIds,
            remoteCorrections: file.corrections,
            remoteDeleted: file.deletedIds ?? [:],
            now: Date().timeIntervalSince1970
        )
        let changed = (corrections != merged.corrections)
        corrections = merged.corrections
        deletedIds = merged.deletedIds
        if changed {
            onMemoryChanged?()
        }
    }

    func saveMemoryToDisk() {
        refreshSyncBackendStatus()
        let dir = syncDirectoryURL
        let url = memoryFileURL
        let now = Date().timeIntervalSince1970
        let localSnapshot = corrections
        let localTombstones = deletedIds

        Task.detached(priority: .utility) { [weak self] in
            VoiceHostConfig.migrateLegacySharedDataIfNeeded(includeStandalonePrefs: false)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordError: NSError?
            var finalCorrections = localSnapshot
            var finalTombstones = localTombstones

            coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordError) { writeURL in
                var remoteCorrections: [MemoryCorrection] = []
                var remoteDeleted: [String: TimeInterval] = [:]
                if let existingData = try? Data(contentsOf: writeURL),
                   let existing = try? JSONDecoder().decode(SyncedVoiceMemoryFile.self, from: existingData) {
                    remoteCorrections = existing.corrections
                    remoteDeleted = existing.deletedIds ?? [:]
                }

                let merged = Self.mergeMemory(
                    localCorrections: localSnapshot,
                    localDeleted: localTombstones,
                    remoteCorrections: remoteCorrections,
                    remoteDeleted: remoteDeleted,
                    now: now
                )
                finalCorrections = merged.corrections
                finalTombstones = merged.deletedIds

                let payload = SyncedVoiceMemoryFile(
                    version: 2,
                    corrections: merged.corrections,
                    deletedIds: merged.deletedIds.isEmpty ? nil : merged.deletedIds
                )
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                if let data = try? encoder.encode(payload) {
                    try? data.write(to: writeURL, options: .atomic)
                }
            }

            if let coordError {
                Ji8VoiceLog.write("memory.writeCoordError=\(coordError.localizedDescription)")
            }

            let mergedCorr = finalCorrections
            let mergedDel = finalTombstones
            await self?.reconcileSavedMemory(remoteCorrections: mergedCorr, remoteDeleted: mergedDel)
        }
    }

    private func reconcileSavedMemory(remoteCorrections: [MemoryCorrection], remoteDeleted: [String: TimeInterval]) {
        let reconciled = Self.mergeMemory(
            localCorrections: corrections,
            localDeleted: deletedIds,
            remoteCorrections: remoteCorrections,
            remoteDeleted: remoteDeleted,
            now: Date().timeIntervalSince1970
        )
        corrections = reconciled.corrections
        deletedIds = reconciled.deletedIds
    }

    func loadSyncedPreferencesAsync() async -> SyncedPreferencesFile? {
        guard VoiceHostConfig.current.syncStandalonePrefsCloud else { return nil }
        refreshSyncBackendStatus()
        let url = syncedPreferencesURL
        return await Task.detached(priority: .utility) { () -> SyncedPreferencesFile? in
            VoiceHostConfig.migrateLegacySharedDataIfNeeded(includeStandalonePrefs: true)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            var prefs: SyncedPreferencesFile?
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordError: NSError?
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
                if let data = try? Data(contentsOf: readURL) {
                    prefs = try? JSONDecoder().decode(SyncedPreferencesFile.self, from: data)
                }
            }
            return prefs
        }.value
    }

    func saveSyncedPreferences(_ prefs: SyncedPreferencesFile) {
        guard VoiceHostConfig.current.syncStandalonePrefsCloud else { return }
        refreshSyncBackendStatus()
        let dir = syncDirectoryURL
        let url = syncedPreferencesURL

        Task.detached(priority: .utility) {
            VoiceHostConfig.migrateLegacySharedDataIfNeeded(includeStandalonePrefs: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordError: NSError?
            coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordError) { writeURL in
                if let existingData = try? Data(contentsOf: writeURL),
                   let existing = try? JSONDecoder().decode(SyncedPreferencesFile.self, from: existingData),
                   existing.updatedAt > prefs.updatedAt {
                    return
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                if let data = try? encoder.encode(prefs) {
                    try? data.write(to: writeURL, options: .atomic)
                }
            }
            if let coordError {
                Ji8VoiceLog.write("prefs.writeCoordError=\(coordError.localizedDescription)")
            }
        }
    }

    /// Gently observes the focused text field for up to ~15s after pasting to learn manual word fixes.
    /// Zero idle overhead once observation ends.
    func beginObservingEdit(injectedText: String) {
        stopObservingEdit()
        let clean = injectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AXIsProcessTrusted(), clean.count >= 2, clean.count <= 320 else { return }

        enableManualAccessibilityOnFrontmostApp()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            if !self.captureBaselineAndStartTimer(injectedText: clean) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    _ = self?.captureBaselineAndStartTimer(injectedText: clean)
                }
            }
        }
    }

    func stopObservingEdit() {
        observeTimer?.invalidate()
        observeTimer = nil
        observedElement = nil
        observedInjectedText = ""
        observedBaselineValue = ""
        observedLastValue = ""
        observedLastValidNonEmptyValue = ""
        observedStableTicks = 0
        observedTotalTicks = 0
        observedRangeStart = -1
    }

    func prewarmAccessibilityOnFrontmostApp() {
        guard AXIsProcessTrusted() else { return }
        enableManualAccessibilityOnFrontmostApp()
    }

    private func enableManualAccessibilityOnFrontmostApp() {
        if axEnhancedPIDs.count > 40 {
            let livePIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
            axEnhancedPIDs.formIntersection(livePIDs)
        }
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return }
        let pid = frontApp.processIdentifier
        guard !axEnhancedPIDs.contains(pid) else { return }
        axEnhancedPIDs.insert(pid)
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        Ji8VoiceLog.write("memory.prewarmAX app=\(frontApp.localizedName ?? "unknown") pid=\(pid)")
    }

    @discardableResult
    private func captureBaselineAndStartTimer(injectedText: String) -> Bool {
        let appName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "unknown"
        guard let element = Self.focusedAXElement() else {
            Ji8VoiceLog.write("memory.captureBaseline failed=no_focused_element app=\(appName)")
            return false
        }
        let role = Self.readAXRole(element) ?? "unknown"
        guard let currentText = Self.readAXStringValue(element), !currentText.isEmpty else {
            Ji8VoiceLog.write("memory.captureBaseline failed=empty_ax_value app=\(appName) role=\(role)")
            return false
        }
        guard let range = currentText.range(of: injectedText, options: .backwards) else {
            Ji8VoiceLog.write("memory.captureBaseline failed=injected_not_found app=\(appName) role=\(role) axLen=\(currentText.count) injLen=\(injectedText.count)")
            return false
        }
        Ji8VoiceLog.write("memory.captureBaseline ok app=\(appName) role=\(role) axLen=\(currentText.count) injLen=\(injectedText.count)")

        let startOffset = currentText.distance(from: currentText.startIndex, to: range.lowerBound)
        self.observedElement = element
        self.observedInjectedText = injectedText
        self.observedBaselineValue = currentText
        self.observedLastValue = currentText
        self.observedLastValidNonEmptyValue = currentText
        self.observedRangeStart = startOffset
        self.observedStableTicks = 0
        self.observedTotalTicks = 0

        let timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickEditObservation()
            }
        }
        self.observeTimer = timer
        return true
    }

    private func tickEditObservation() {
        observedTotalTicks += 1
        guard observedTotalTicks <= 42, let element = observedElement else {
            finalizeObservationIfChanged()
            stopObservingEdit()
            return
        }

        // Pause observation while Chinese IME (e.g. Rime/Squirrel with inline_preedit) has uncommitted marked text.
        if Self.hasActiveMarkedText(element) {
            observedStableTicks = 0
            return
        }

        guard let latest = Self.readAXStringValue(element) else {
            finalizeObservationIfChanged()
            stopObservingEdit()
            return
        }

        if latest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if observedLastValidNonEmptyValue != observedBaselineValue {
                learnFromChange(beforeDoc: observedBaselineValue, afterDoc: observedLastValidNonEmptyValue)
            }
            stopObservingEdit()
            return
        }

        if latest == observedLastValue {
            if latest != observedBaselineValue {
                observedStableTicks += 1
                if observedStableTicks >= 5 {
                    let learnedAny = learnFromChange(beforeDoc: observedBaselineValue, afterDoc: latest)
                    if learnedAny {
                        observedBaselineValue = latest
                        observedLastValidNonEmptyValue = latest
                        observedStableTicks = 0
                    } else if observedStableTicks >= 10 {
                        stopObservingEdit()
                    }
                }
            }
        } else {
            observedLastValue = latest
            observedLastValidNonEmptyValue = latest
            observedStableTicks = 0
        }
    }

    private func finalizeObservationIfChanged() {
        if let element = observedElement, Self.hasActiveMarkedText(element) {
            return
        }
        let candidate = observedLastValidNonEmptyValue
        if !candidate.isEmpty && candidate != observedBaselineValue {
            _ = learnFromChange(beforeDoc: observedBaselineValue, afterDoc: candidate)
        }
    }

    @discardableResult
    private func learnFromChange(beforeDoc: String, afterDoc: String) -> Bool {
        let pairs = Self.extractLocalizedReplacements(
            originalInjected: observedInjectedText,
            beforeDoc: beforeDoc,
            afterDoc: afterDoc,
            injectedStartOffset: observedRangeStart
        )
        guard !pairs.isEmpty else { return false }

        let now = Date().timeIntervalSince1970
        var lastPair: (String, String)?

        for (wrong, right) in pairs {
            let newID = "\(wrong)=>\(right)"
            deletedIds.removeValue(forKey: newID)
            if let idx = corrections.firstIndex(where: { $0.wrong == wrong && $0.right == right }) {
                corrections[idx].count += 1
                corrections[idx].updatedAt = now
            } else {
                corrections.removeAll { $0.wrong == wrong }
                corrections.append(MemoryCorrection(wrong: wrong, right: right, count: 1, updatedAt: now))
            }
            lastPair = (wrong, right)
        }

        if corrections.count > 300 {
            corrections.sort { $0.updatedAt > $1.updatedAt }
            corrections = Array(corrections.prefix(300))
        }

        if let p = lastPair {
            lastLearnedSummary = "\(p.0) → \(p.1)"
        }
        Ji8VoiceLog.write("memory.learned pairs=\(pairs.count) total=\(corrections.count) iCloud=\(iCloudSyncActive)")
        saveMemoryToDisk()
        onMemoryChanged?()
        return true
    }

    static func extractLocalizedReplacement(
        originalInjected: String,
        beforeDoc: String,
        afterDoc: String,
        injectedStartOffset: Int
    ) -> (String, String)? {
        extractLocalizedReplacements(
            originalInjected: originalInjected,
            beforeDoc: beforeDoc,
            afterDoc: afterDoc,
            injectedStartOffset: injectedStartOffset
        ).first
    }

    static func extractLocalizedReplacements(
        originalInjected: String,
        beforeDoc: String,
        afterDoc: String,
        injectedStartOffset: Int
    ) -> [(String, String)] {
        let beforeChars = Array(beforeDoc)
        let afterChars = Array(afterDoc)
        let injectedChars = Array(originalInjected)

        guard injectedStartOffset >= 0,
              injectedStartOffset + injectedChars.count <= beforeChars.count else {
            return []
        }

        var prefixLen = 0
        let minLen = min(beforeChars.count, afterChars.count)
        while prefixLen < minLen && beforeChars[prefixLen] == afterChars[prefixLen] {
            prefixLen += 1
        }

        var suffixLen = 0
        while suffixLen < (minLen - prefixLen)
                && beforeChars[beforeChars.count - 1 - suffixLen] == afterChars[afterChars.count - 1 - suffixLen] {
            suffixLen += 1
        }

        let beforeStart = prefixLen
        let beforeEnd = beforeChars.count - suffixLen
        let afterStart = prefixLen
        let afterEnd = afterChars.count - suffixLen

        let injectedEnd = min(beforeChars.count, injectedStartOffset + max(injectedChars.count + 24, injectedChars.count))
        guard beforeStart >= max(0, injectedStartOffset - 2), beforeEnd <= injectedEnd else {
            return []
        }

        let spanWrong = String(beforeChars[beforeStart..<beforeEnd])
        let spanRight = String(afterChars[afterStart..<afterEnd])

        let separators = CharacterSet(charactersIn: "，,。！？!?;；、\n")
        let hasClauseSeparator = spanWrong.rangeOfCharacter(from: separators) != nil
            || spanRight.rangeOfCharacter(from: separators) != nil

        if !hasClauseSeparator,
           let single = validatePair(rawWrong: spanWrong, rawRight: spanRight, utteranceLength: injectedChars.count) {
            return [single]
        }

        let wrongClauses = spanWrong.components(separatedBy: separators)
        let rightClauses = spanRight.components(separatedBy: separators)
        guard wrongClauses.count == rightClauses.count, wrongClauses.count > 1 else {
            return []
        }

        var results: [(String, String)] = []
        for (wc, rc) in zip(wrongClauses, rightClauses) where wc != rc {
            let wArr = Array(wc)
            let rArr = Array(rc)
            var p = 0
            let m = min(wArr.count, rArr.count)
            while p < m && wArr[p] == rArr[p] { p += 1 }
            var s = 0
            while s < (m - p) && wArr[wArr.count - 1 - s] == rArr[rArr.count - 1 - s] { s += 1 }
            let subW = String(wArr[p..<(wArr.count - s)])
            let subR = String(rArr[p..<(rArr.count - s)])
            if let pair = validatePair(rawWrong: subW, rawRight: subR, utteranceLength: max(wArr.count, injectedChars.count)) {
                results.append(pair)
            }
        }
        return results
    }

    private static func validatePair(rawWrong: String, rawRight: String, utteranceLength: Int) -> (String, String)? {
        let wrong = rawWrong.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = rawRight.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !wrong.isEmpty, !right.isEmpty, wrong != right else { return nil }
        guard wrong.count <= 12, right.count <= 16 else { return nil }
        if utteranceLength >= 6 && wrong.count >= utteranceLength - 1 {
            return nil
        }

        let alnum = CharacterSet.alphanumerics
        guard wrong.unicodeScalars.contains(where: { alnum.contains($0) }),
              right.unicodeScalars.contains(where: { alnum.contains($0) }) else {
            return nil
        }
        guard !wrong.contains("\n"), !right.contains("\n") else { return nil }

        let wrongHasCJK = wrong.unicodeScalars.contains(where: Self.isCJK)
        let rightHasCJK = right.unicodeScalars.contains(where: Self.isCJK)
        let rightIsPureLowerASCII = right.allSatisfy({ $0.isASCII && ($0.isLowercase || $0 == " " || $0 == "'") })
        let wrongIsPureLowerASCII = wrong.allSatisfy({ $0.isASCII && ($0.isLowercase || $0 == "'" || $0 == " ") })

        if right.contains("'") && right.allSatisfy({ $0.isASCII }) {
            return nil
        }
        if wrongHasCJK && rightIsPureLowerASCII {
            return nil
        }
        if wrongIsPureLowerASCII && rightHasCJK {
            return nil
        }

        return (wrong, right)
    }

    private static func isCJK(_ scalar: UnicodeScalar) -> Bool {
        (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
    }

    nonisolated private static func mergeMemory(
        localCorrections: [MemoryCorrection],
        localDeleted: [String: TimeInterval],
        remoteCorrections: [MemoryCorrection],
        remoteDeleted: [String: TimeInterval],
        now: TimeInterval
    ) -> (corrections: [MemoryCorrection], deletedIds: [String: TimeInterval]) {
        let cutoff = now - tombstoneRetentionSeconds
        var mergedDeleted: [String: TimeInterval] = [:]
        for (id, ts) in localDeleted where ts >= cutoff {
            mergedDeleted[id] = max(mergedDeleted[id] ?? 0, ts)
        }
        for (id, ts) in remoteDeleted where ts >= cutoff {
            mergedDeleted[id] = max(mergedDeleted[id] ?? 0, ts)
        }

        var map: [String: MemoryCorrection] = [:]
        for item in localCorrections {
            map[item.id] = item
        }
        for item in remoteCorrections {
            if let existing = map[item.id] {
                if item.updatedAt >= existing.updatedAt {
                    map[item.id] = MemoryCorrection(
                        wrong: item.wrong,
                        right: item.right,
                        count: max(item.count, existing.count),
                        updatedAt: item.updatedAt
                    )
                }
            } else {
                map[item.id] = item
            }
        }

        var survivors: [MemoryCorrection] = []
        for (id, item) in map {
            if let deletedAt = mergedDeleted[id], deletedAt >= item.updatedAt {
                continue
            }
            if let deletedAt = mergedDeleted[id], item.updatedAt > deletedAt {
                mergedDeleted.removeValue(forKey: id)
            }
            survivors.append(item)
        }
        survivors.sort { $0.updatedAt > $1.updatedAt }
        return (survivors, mergedDeleted)
    }

    private static func hasActiveMarkedText(_ element: AXUIElement) -> Bool {
        var markedRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, "AXMarkedTextRange" as CFString, &markedRef)
        guard err == .success, let markedRef, CFGetTypeID(markedRef) == AXValueGetTypeID() else {
            return false
        }
        var range = CFRange(location: 0, length: 0)
        if AXValueGetValue(markedRef as! AXValue, .cfRange, &range) {
            return range.length > 0
        }
        return false
    }

    private static func focusedAXElement() -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focused)
        if err == .success, let focused {
            return (focused as! AXUIElement)
        }
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            let appEl = AXUIElementCreateApplication(pid)
            var appFocused: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &appFocused) == .success,
               let appFocused {
                return (appFocused as! AXUIElement)
            }
        }
        return nil
    }

    private static func readAXRole(_ element: AXUIElement) -> String? {
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success else { return nil }
        return roleRef as? String
    }

    private static func readAXStringValue(_ element: AXUIElement) -> String? {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
           let str = value as? String, !str.isEmpty {
            return str
        }
        var childrenRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
           let children = childrenRef as? [AXUIElement], !children.isEmpty {
            var pieces: [String] = []
            for child in children.prefix(12) {
                var childVal: CFTypeRef?
                if AXUIElementCopyAttributeValue(child, kAXValueAttribute as CFString, &childVal) == .success,
                   let s = childVal as? String, !s.isEmpty {
                    pieces.append(s)
                }
            }
            if !pieces.isEmpty {
                return pieces.joined(separator: "\n")
            }
        }
        return nil
    }
}

/// Lightweight local-only diagnostic logger (`~/Library/Logs/Ji8-Voice.log`, capped at 200 KB).
/// Logs only lifecycle states, error codes, and AX diagnostics — never private text.
enum Ji8VoiceLog {
    private static let lock = NSLock()
    private static let maxBytes: UInt64 = 200_000

    static var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Ji8-Voice.log")
    }

    static var appVersionLabel: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleShortVersionString"] as? String ?? "1.1.0"
    }

    static var appBuildNumber: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleVersion"] as? String ?? "110"
    }

    static func write(_ message: String) {
        lock.lock()
        defer { lock.unlock() }

        let url = logURL
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? UInt64, size > maxBytes {
            try? fm.removeItem(at: url)
        }

        let formatter = ISO8601DateFormatter()
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        if fm.fileExists(atPath: url.path),
           let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }
}
