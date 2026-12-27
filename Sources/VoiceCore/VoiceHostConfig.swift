import Foundation

/// Lifecycle phase emitted by `DictationCoordinator` so host apps (e.g. Ji8 Input)
/// can mute typing sounds during voice capture or safely flush IME preedit before paste.
enum VoiceRecordingPhase: String, Sendable {
    case start
    case commit
    case end
}

/// Host-injected configuration that keeps `VoiceCore` 100% single-source across
/// standalone `Ji8-Voice` and integrated `Ji8-Input` with zero `#if` divergence.
struct VoiceHostConfig {
    let sourceTag: String
    let ownBundleID: String
    let peerBundleIDs: [String]
    let peerDisplayName: String
    let overlayReadyTitle: String
    let syncStandalonePrefsCloud: Bool
    let manageLoginItemInternally: Bool
    let deviceIdProvider: () -> String
    let onRecordingPhaseChanged: (@MainActor (VoiceRecordingPhase) -> Void)?
    let onVoiceCharsCommitted: (@MainActor (Int) -> Void)?

    init(
        sourceTag: String,
        ownBundleID: String,
        peerBundleIDs: [String],
        peerDisplayName: String,
        overlayReadyTitle: String = "Ji8语音 就绪",
        syncStandalonePrefsCloud: Bool,
        manageLoginItemInternally: Bool = true,
        deviceIdProvider: @escaping () -> String = VoiceHostConfig.defaultDeviceID,
        onRecordingPhaseChanged: (@MainActor (VoiceRecordingPhase) -> Void)? = nil,
        onVoiceCharsCommitted: (@MainActor (Int) -> Void)? = nil
    ) {
        self.sourceTag = sourceTag
        self.ownBundleID = ownBundleID
        self.peerBundleIDs = peerBundleIDs
        self.peerDisplayName = peerDisplayName
        self.overlayReadyTitle = overlayReadyTitle
        self.syncStandalonePrefsCloud = syncStandalonePrefsCloud
        self.manageLoginItemInternally = manageLoginItemInternally
        self.deviceIdProvider = deviceIdProvider
        self.onRecordingPhaseChanged = onRecordingPhaseChanged
        self.onVoiceCharsCommitted = onVoiceCharsCommitted
    }

    static func standaloneDefault() -> VoiceHostConfig {
        VoiceHostConfig(
            sourceTag: "voice",
            ownBundleID: "org.ji8.voice",
            peerBundleIDs: ["org.ji8.input", "com.deepmindfuck.saobao.input"],
            peerDisplayName: "鸡8输入法",
            overlayReadyTitle: "Ji8语音 就绪",
            syncStandalonePrefsCloud: true,
            manageLoginItemInternally: true
        )
    }

    @MainActor
    private(set) static var current: VoiceHostConfig = .standaloneDefault()

    @MainActor
    static func configure(_ config: VoiceHostConfig) {
        current = config
    }

    /// Unified shared directory for `memory.json` and `voice_stats/` across both editions.
    /// Prefers iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs/Ji8-Voice`)
    /// and falls back cleanly to `~/Library/Application Support/Ji8VoiceShared`.
    nonisolated static var sharedCloudDirectoryURL: URL {
        let fm = FileManager.default
        let cloudDocs = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: cloudDocs.path, isDirectory: &isDir), isDir.boolValue {
            return cloudDocs.appendingPathComponent("Ji8-Voice", isDirectory: true)
        }
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("Ji8VoiceShared", isDirectory: true)
    }

    nonisolated static var legacySharedCloudDirectoryURL: URL {
        let fm = FileManager.default
        let cloudDocs = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: cloudDocs.path, isDirectory: &isDir), isDir.boolValue {
            return cloudDocs.appendingPathComponent("SaoBao-Voice", isDirectory: true)
        }
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("SaoBaoVoiceShared", isDirectory: true)
    }

    nonisolated static var isICloudDriveAvailable: Bool {
        let cloudDocs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: cloudDocs.path, isDirectory: &isDir) && isDir.boolValue
    }

    private nonisolated static let sharedMigrationLock = NSLock()
    private nonisolated static let prefsMigrationLock = NSLock()
    private nonisolated(unsafe) static var didMigrateSharedData = false
    private nonisolated(unsafe) static var didMigrateStandalonePrefs = false

    /// Losslessly copies legacy `SaoBao-Voice/` shared `memory.json`, `voice_stats/`,
    /// and (when standalone) `preferences.json` into `Ji8-Voice/` on background threads.
    /// Holds dedicated per-domain locks across the full copy critical section so concurrent
    /// cold-start readers wait for migration to finish off the main thread without ever
    /// deleting legacy folders.
    nonisolated static func migrateLegacySharedDataIfNeeded(includeStandalonePrefs: Bool = false) {
        let fm = FileManager.default
        let legacyDir = legacySharedCloudDirectoryURL
        let newDir = sharedCloudDirectoryURL

        sharedMigrationLock.lock()
        do {
            defer { sharedMigrationLock.unlock() }
            if !didMigrateSharedData {
                defer { didMigrateSharedData = true }
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: legacyDir.path, isDirectory: &isDir), isDir.boolValue {
                    let coordinator = NSFileCoordinator(filePresenter: nil)

                    // 1. Copy memory.json if absent in new directory
                    let oldMem = legacyDir.appendingPathComponent("memory.json")
                    let newMem = newDir.appendingPathComponent("memory.json")
                    if !fm.fileExists(atPath: newMem.path), fm.fileExists(atPath: oldMem.path) {
                        try? fm.createDirectory(at: newDir, withIntermediateDirectories: true)
                        var readErr: NSError?
                        var copiedData: Data?
                        coordinator.coordinate(readingItemAt: oldMem, options: [], error: &readErr) { src in
                            copiedData = try? Data(contentsOf: src)
                        }
                        if let data = copiedData {
                            var writeErr: NSError?
                            coordinator.coordinate(writingItemAt: newMem, options: .forReplacing, error: &writeErr) { dst in
                                try? data.write(to: dst, options: .atomic)
                            }
                            Ji8VoiceLog.write("migration.copied legacy memory.json -> Ji8-Voice")
                        }
                    }

                    // 2. Copy voice_stats/*.tsv files if not yet present in new directory
                    let oldStatsDir = legacyDir.appendingPathComponent("voice_stats", isDirectory: true)
                    let newStatsDir = newDir.appendingPathComponent("voice_stats", isDirectory: true)
                    if let oldFiles = try? fm.contentsOfDirectory(at: oldStatsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                        let tsvs = oldFiles.filter { $0.pathExtension.lowercased() == "tsv" && $0.lastPathComponent.hasPrefix("voice_") }
                        if !tsvs.isEmpty {
                            try? fm.createDirectory(at: newStatsDir, withIntermediateDirectories: true)
                            var copiedCount = 0
                            for srcFile in tsvs {
                                let dstFile = newStatsDir.appendingPathComponent(srcFile.lastPathComponent)
                                guard !fm.fileExists(atPath: dstFile.path) else { continue }
                                var rErr: NSError?
                                var fileData: Data?
                                coordinator.coordinate(readingItemAt: srcFile, options: [], error: &rErr) { url in
                                    fileData = try? Data(contentsOf: url)
                                }
                                if let data = fileData {
                                    var wErr: NSError?
                                    coordinator.coordinate(writingItemAt: dstFile, options: .forReplacing, error: &wErr) { url in
                                        try? data.write(to: url, options: .atomic)
                                    }
                                    copiedCount += 1
                                }
                            }
                            if copiedCount > 0 {
                                Ji8VoiceLog.write("migration.copied \(copiedCount) legacy voice_stats tsv files -> Ji8-Voice")
                            }
                        }
                    }
                }
            }
        }

        if includeStandalonePrefs {
            prefsMigrationLock.lock()
            do {
                defer { prefsMigrationLock.unlock() }
                if !didMigrateStandalonePrefs {
                    defer { didMigrateStandalonePrefs = true }
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: legacyDir.path, isDirectory: &isDir), isDir.boolValue {
                        let oldPrefs = legacyDir.appendingPathComponent("preferences.json")
                        let newPrefs = newDir.appendingPathComponent("preferences.json")
                        if !fm.fileExists(atPath: newPrefs.path), fm.fileExists(atPath: oldPrefs.path) {
                            try? fm.createDirectory(at: newDir, withIntermediateDirectories: true)
                            let coordinator = NSFileCoordinator(filePresenter: nil)
                            var rErr: NSError?
                            var data: Data?
                            coordinator.coordinate(readingItemAt: oldPrefs, options: [], error: &rErr) { url in
                                data = try? Data(contentsOf: url)
                            }
                            if let data {
                                var wErr: NSError?
                                coordinator.coordinate(writingItemAt: newPrefs, options: .forReplacing, error: &wErr) { url in
                                    try? data.write(to: url, options: .atomic)
                                }
                                Ji8VoiceLog.write("migration.copied legacy standalone preferences.json -> Ji8-Voice")
                            }
                        }
                    }
                }
            }
        }
    }

    /// Stable, filename-safe per-machine device identifier without invoking external CLI tools.
    nonisolated static func defaultDeviceID() -> String {
        let defaultsKey = "SB.v1.sharedDeviceID"
        if let cached = UserDefaults.standard.string(forKey: defaultsKey), !cached.isEmpty {
            return cached
        }
        let rawHost = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        let cleaned = rawHost
            .lowercased()
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map { String($0) }
            .joined()
        let prefix = String(cleaned.prefix(12))
        let suffix = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(6))
        let generated = prefix.isEmpty ? "mac-\(suffix)" : "\(prefix)-\(suffix)"
        UserDefaults.standard.set(generated, forKey: defaultsKey)
        return generated
    }
}
