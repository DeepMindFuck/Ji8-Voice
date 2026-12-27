import Foundation
import Combine
import Cocoa
import ServiceManagement

enum KeyboardPreset: String, CaseIterable, Identifiable {
    case dictationF5 = "dictationF5"
    case rightOption = "rightOption"
    case fnKey = "fnKey"
    case rightCommand = "rightCommand"
    case custom = "custom"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .dictationF5: return "🎙️ F5"
        case .rightOption: return "右 ⌥"
        case .fnKey: return "Fn / 🌐"
        case .rightCommand: return "右 ⌘"
        case .custom: return "自定义"
        }
    }

    var displayTitle: String {
        switch self {
        case .dictationF5: return "MacBook 🎙️ 语音键 (F5)"
        case .rightOption: return "右 ⌥ Option"
        case .fnKey: return "Fn / 🌐 地球键"
        case .rightCommand: return "右 ⌘ Command"
        case .custom: return "自定义按键"
        }
    }
}

enum KeyboardActionMode: String, CaseIterable, Identifiable {
    case smartDual = "smartDual"
    case holdOnly = "holdOnly"
    case toggleOnly = "toggleOnly"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .smartDual: return "智能双模"
        case .holdOnly: return "仅长按"
        case .toggleOnly: return "仅点按"
        }
    }
}

enum MouseShortPressAction: String, CaseIterable, Identifiable {
    case sendBackShortcut = "sendBackShortcut"
    case replayOriginalButton = "replayOriginalButton"
    case noneImmediateVoice = "noneImmediateVoice"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .sendBackShortcut: return "返回 ⌘["
        case .replayOriginalButton: return "原按键"
        case .noneImmediateVoice: return "独占语音"
        }
    }
}

enum MenuBarIconStyle: String, CaseIterable, Identifiable {
    case color = "color"
    case monochrome = "monochrome"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .color: return "彩色"
        case .monochrome: return "白色"
        }
    }
}

enum VoiceSettingsTab: Int, CaseIterable, Identifiable {
    case triggers = 0
    case permissionsAndMemory = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .triggers: return "快捷键"
        case .permissionsAndMemory: return "权限与记忆"
        }
    }
}

struct TriggerConfigSnapshot: Sendable {
    let keyboardEnabled: Bool
    let keyboardPreset: KeyboardPreset
    let keyboardActionMode: KeyboardActionMode
    let customKeyCode: Int64
    let customKeyModifiersRaw: UInt64
    let customKeyIsModifierOnly: Bool

    let mouseEnabled: Bool
    let mouseButtonNumber: Int64
    let mouseShortPressAction: MouseShortPressAction

    let holdThreshold: TimeInterval
    let isRecordingKeyboard: Bool
    let isRecordingMouse: Bool
}

final class TriggerSnapshotBox: @unchecked Sendable {
    static let shared = TriggerSnapshotBox()
    private let lock = NSLock()
    private var snapshot = TriggerConfigSnapshot(
        keyboardEnabled: true,
        keyboardPreset: .rightOption,
        keyboardActionMode: .smartDual,
        customKeyCode: 0,
        customKeyModifiersRaw: 0,
        customKeyIsModifierOnly: false,
        mouseEnabled: true,
        mouseButtonNumber: 2,
        mouseShortPressAction: .sendBackShortcut,
        holdThreshold: 0.25,
        isRecordingKeyboard: false,
        isRecordingMouse: false
    )

    func get() -> TriggerConfigSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    func set(_ newValue: TriggerConfigSnapshot) {
        lock.lock()
        snapshot = newValue
        lock.unlock()
    }
}

@MainActor
final class TriggerSettings: ObservableObject {
    static let shared = TriggerSettings()

    private let defaults = UserDefaults.standard
    private var isBootstrapping = true

    @Published var selectedTab: VoiceSettingsTab = .triggers

    @Published var keyboardEnabled: Bool {
        didSet { save("keyboardEnabled", keyboardEnabled) }
    }
    @Published var keyboardPreset: KeyboardPreset {
        didSet { save("keyboardPreset", keyboardPreset.rawValue) }
    }
    @Published var keyboardActionMode: KeyboardActionMode {
        didSet { save("keyboardActionMode", keyboardActionMode.rawValue) }
    }
    @Published var customKeyCode: Int64 {
        didSet { save("customKeyCode", Int(customKeyCode)) }
    }
    @Published var customKeyModifiersRaw: UInt64 {
        didSet { save("customKeyModifiersRaw", Int64(bitPattern: customKeyModifiersRaw)) }
    }
    @Published var customKeyIsModifierOnly: Bool {
        didSet { save("customKeyIsModifierOnly", customKeyIsModifierOnly) }
    }
    @Published var customKeyLabel: String {
        didSet { save("customKeyLabel", customKeyLabel) }
    }

    @Published var mouseEnabled: Bool {
        didSet { save("mouseEnabled", mouseEnabled) }
    }
    @Published var mouseButtonNumber: Int64 {
        didSet { save("mouseButtonNumber", Int(mouseButtonNumber)) }
    }
    @Published var mouseShortPressAction: MouseShortPressAction {
        didSet { save("mouseShortPressAction", mouseShortPressAction.rawValue) }
    }

    @Published var holdThreshold: Double {
        didSet { save("holdThreshold", holdThreshold) }
    }
    @Published var menuBarIconStyle: MenuBarIconStyle {
        didSet { save("menuBarIconStyle", menuBarIconStyle.rawValue) }
    }
    @Published var restoreClipboardAfterPaste: Bool {
        didSet { save("restoreClipboardAfterPaste", restoreClipboardAfterPaste) }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            guard !isBootstrapping else { return }
            if VoiceHostConfig.current.manageLoginItemInternally {
                applyLaunchAtLogin(launchAtLogin)
            }
        }
    }

    @Published var isRecordingKeyboard: Bool = false {
        didSet { refreshSnapshot() }
    }
    @Published var isRecordingMouse: Bool = false {
        didSet { refreshSnapshot() }
    }

    /// Warns users who bind bare Left/Right Shift that it may conflict with Rime/Squirrel Shift CN/EN toggle.
    var hasShiftConflictWarning: Bool {
        keyboardEnabled
            && keyboardPreset == .custom
            && customKeyIsModifierOnly
            && (customKeyCode == 56 || customKeyCode == 60)
    }

    private init() {
        let d = UserDefaults.standard
        let hasInit = d.bool(forKey: "SB.v1.initialized")

        self.keyboardEnabled = hasInit ? d.bool(forKey: "SB.v1.keyboardEnabled") : true
        if let raw = d.string(forKey: "SB.v1.keyboardPreset"), let p = KeyboardPreset(rawValue: raw) {
            self.keyboardPreset = p
        } else {
            self.keyboardPreset = .rightOption
        }
        if let raw = d.string(forKey: "SB.v1.keyboardActionMode"), let m = KeyboardActionMode(rawValue: raw) {
            self.keyboardActionMode = m
        } else {
            self.keyboardActionMode = .smartDual
        }
        self.customKeyCode = Int64(d.integer(forKey: "SB.v1.customKeyCode"))
        self.customKeyModifiersRaw = UInt64(bitPattern: Int64(d.object(forKey: "SB.v1.customKeyModifiersRaw") as? Int64 ?? 0))
        self.customKeyIsModifierOnly = d.bool(forKey: "SB.v1.customKeyIsModifierOnly")
        self.customKeyLabel = d.string(forKey: "SB.v1.customKeyLabel") ?? "未录制"

        self.mouseEnabled = hasInit ? d.bool(forKey: "SB.v1.mouseEnabled") : true
        self.mouseButtonNumber = hasInit ? Int64(d.integer(forKey: "SB.v1.mouseButtonNumber")) : 2
        if let raw = d.string(forKey: "SB.v1.mouseShortPressAction"), let a = MouseShortPressAction(rawValue: raw) {
            self.mouseShortPressAction = a
        } else {
            self.mouseShortPressAction = .sendBackShortcut
        }

        let savedThreshold = d.double(forKey: "SB.v1.holdThreshold")
        self.holdThreshold = (savedThreshold >= 0.15 && savedThreshold <= 0.60) ? savedThreshold : 0.25
        if let raw = d.string(forKey: "SB.v1.menuBarIconStyle"), let style = MenuBarIconStyle(rawValue: raw) {
            self.menuBarIconStyle = style
        } else {
            self.menuBarIconStyle = .color
        }

        if d.object(forKey: "SB.v1.restoreClipboardAfterPaste") != nil {
            self.restoreClipboardAfterPaste = d.bool(forKey: "SB.v1.restoreClipboardAfterPaste")
        } else {
            self.restoreClipboardAfterPaste = true
        }

        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        self.isBootstrapping = false

        if !hasInit {
            d.set(true, forKey: "SB.v1.initialized")
            persistAllDefaults()
        }

        refreshSnapshot()

        // Pull newer standalone cloud preferences asynchronously so cold launch never stalls on iCloud Drive.
        if VoiceHostConfig.current.syncStandalonePrefsCloud {
            Task { @MainActor [weak self] in
                guard let synced = await VoiceMemoryStore.shared.loadSyncedPreferencesAsync(),
                      let self else { return }
                let latestLocalUpdatedAt = self.defaults.double(forKey: "SB.v1.prefsUpdatedAt")
                guard synced.updatedAt > latestLocalUpdatedAt else { return }
                self.applySyncedPreferences(synced)
            }
        }
    }

    private func applySyncedPreferences(_ s: SyncedPreferencesFile) {
        isBootstrapping = true
        keyboardEnabled = s.keyboardEnabled
        keyboardPreset = KeyboardPreset(rawValue: s.keyboardPreset) ?? .rightOption
        keyboardActionMode = KeyboardActionMode(rawValue: s.keyboardActionMode) ?? .smartDual
        customKeyCode = s.customKeyCode
        customKeyModifiersRaw = s.customKeyModifiersRaw
        customKeyIsModifierOnly = s.customKeyIsModifierOnly
        customKeyLabel = s.customKeyLabel
        mouseEnabled = s.mouseEnabled
        mouseButtonNumber = s.mouseButtonNumber
        mouseShortPressAction = MouseShortPressAction(rawValue: s.mouseShortPressAction) ?? .sendBackShortcut
        holdThreshold = (s.holdThreshold >= 0.15 && s.holdThreshold <= 0.60) ? s.holdThreshold : 0.25
        menuBarIconStyle = MenuBarIconStyle(rawValue: s.menuBarIconStyle) ?? .color
        restoreClipboardAfterPaste = s.restoreClipboardAfterPaste ?? true
        defaults.set(s.updatedAt, forKey: "SB.v1.prefsUpdatedAt")
        persistAllDefaults()
        isBootstrapping = false
        refreshSnapshot()
    }

    private func save(_ key: String, _ value: Any) {
        guard !isBootstrapping else { return }
        defaults.set(value, forKey: "SB.v1.\(key)")
        let now = Date().timeIntervalSince1970
        defaults.set(now, forKey: "SB.v1.prefsUpdatedAt")
        refreshSnapshot()
        if VoiceHostConfig.current.syncStandalonePrefsCloud {
            syncPreferencesToCloud(updatedAt: now)
        }
    }

    private func persistAllDefaults() {
        defaults.set(keyboardEnabled, forKey: "SB.v1.keyboardEnabled")
        defaults.set(keyboardPreset.rawValue, forKey: "SB.v1.keyboardPreset")
        defaults.set(keyboardActionMode.rawValue, forKey: "SB.v1.keyboardActionMode")
        defaults.set(Int(customKeyCode), forKey: "SB.v1.customKeyCode")
        defaults.set(Int64(bitPattern: customKeyModifiersRaw), forKey: "SB.v1.customKeyModifiersRaw")
        defaults.set(customKeyIsModifierOnly, forKey: "SB.v1.customKeyIsModifierOnly")
        defaults.set(customKeyLabel, forKey: "SB.v1.customKeyLabel")
        defaults.set(mouseEnabled, forKey: "SB.v1.mouseEnabled")
        defaults.set(Int(mouseButtonNumber), forKey: "SB.v1.mouseButtonNumber")
        defaults.set(mouseShortPressAction.rawValue, forKey: "SB.v1.mouseShortPressAction")
        defaults.set(holdThreshold, forKey: "SB.v1.holdThreshold")
        defaults.set(menuBarIconStyle.rawValue, forKey: "SB.v1.menuBarIconStyle")
        defaults.set(restoreClipboardAfterPaste, forKey: "SB.v1.restoreClipboardAfterPaste")
    }

    private func syncPreferencesToCloud(updatedAt: TimeInterval) {
        let prefs = SyncedPreferencesFile(
            version: 2,
            updatedAt: updatedAt,
            keyboardEnabled: keyboardEnabled,
            keyboardPreset: keyboardPreset.rawValue,
            keyboardActionMode: keyboardActionMode.rawValue,
            customKeyCode: customKeyCode,
            customKeyModifiersRaw: customKeyModifiersRaw,
            customKeyIsModifierOnly: customKeyIsModifierOnly,
            customKeyLabel: customKeyLabel,
            mouseEnabled: mouseEnabled,
            mouseButtonNumber: mouseButtonNumber,
            mouseShortPressAction: mouseShortPressAction.rawValue,
            holdThreshold: holdThreshold,
            menuBarIconStyle: menuBarIconStyle.rawValue,
            restoreClipboardAfterPaste: restoreClipboardAfterPaste
        )
        VoiceMemoryStore.shared.saveSyncedPreferences(prefs)
    }

    private func refreshSnapshot() {
        TriggerSnapshotBox.shared.set(TriggerConfigSnapshot(
            keyboardEnabled: keyboardEnabled,
            keyboardPreset: keyboardPreset,
            keyboardActionMode: keyboardActionMode,
            customKeyCode: customKeyCode,
            customKeyModifiersRaw: customKeyModifiersRaw,
            customKeyIsModifierOnly: customKeyIsModifierOnly,
            mouseEnabled: mouseEnabled,
            mouseButtonNumber: mouseButtonNumber,
            mouseShortPressAction: mouseShortPressAction,
            holdThreshold: holdThreshold,
            isRecordingKeyboard: isRecordingKeyboard,
            isRecordingMouse: isRecordingMouse
        ))
    }

    func applyCapturedKeyboard(keyCode: Int64, modifiersRaw: UInt64, isModifierOnly: Bool) {
        if isModifierOnly && keyCode == 61 && modifiersRaw == 0 {
            keyboardPreset = .rightOption
        } else if isModifierOnly && keyCode == 63 && modifiersRaw == 0 {
            keyboardPreset = .fnKey
        } else if isModifierOnly && keyCode == 54 && modifiersRaw == 0 {
            keyboardPreset = .rightCommand
        } else if !isModifierOnly && (keyCode == 176 || keyCode == 96) && modifiersRaw == 0 {
            keyboardPreset = .dictationF5
        } else {
            customKeyCode = keyCode
            customKeyModifiersRaw = modifiersRaw
            customKeyIsModifierOnly = isModifierOnly
            customKeyLabel = KeyCodeFormatter.describe(keyCode: keyCode, modifiersRaw: modifiersRaw, isModifierOnly: isModifierOnly)
            keyboardPreset = .custom
        }
        keyboardEnabled = true
        isRecordingKeyboard = false
    }

    func applyCapturedMouse(buttonNumber: Int64) {
        mouseButtonNumber = buttonNumber
        mouseEnabled = true
        isRecordingMouse = false
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            Ji8VoiceLog.write("launchAtLogin error=\(error.localizedDescription)")
        }
    }
}

enum KeyCodeFormatter {
    static let relevantModifierMask: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    static func mouseButtonName(_ buttonNumber: Int64) -> String {
        switch buttonNumber {
        case 2: return "罗技中键通道 (Button 2)"
        case 3: return "后退侧键 (Button 4)"
        case 4: return "前进侧键 (Button 5)"
        default: return "按键 \(buttonNumber + 1)"
        }
    }

    static func describe(keyCode: Int64, modifiersRaw: UInt64, isModifierOnly: Bool) -> String {
        if isModifierOnly {
            switch keyCode {
            case 54: return "右 ⌘"
            case 55: return "左 ⌘"
            case 56: return "左 ⇧"
            case 60: return "右 ⇧"
            case 58: return "左 ⌥"
            case 61: return "右 ⌥"
            case 59: return "左 ⌃"
            case 62: return "右 ⌃"
            case 63: return "Fn / 🌐"
            case 57: return "⇪ Caps"
            default: return "修饰键(\(keyCode))"
            }
        }

        let flags = CGEventFlags(rawValue: modifiersRaw).intersection(relevantModifierMask)
        var prefix = ""
        if flags.contains(.maskControl) { prefix += "⌃" }
        if flags.contains(.maskAlternate) { prefix += "⌥" }
        if flags.contains(.maskShift) { prefix += "⇧" }
        if flags.contains(.maskCommand) { prefix += "⌘" }
        let name = keyCodeName(keyCode)
        return prefix.isEmpty ? name : "\(prefix)\(name)"
    }

    static func keyCodeName(_ code: Int64) -> String {
        switch code {
        case 176: return "🎙️ 语音键"
        case 96: return "F5"
        case 122: return "F1"; case 120: return "F2"; case 99: return "F3"; case 118: return "F4"
        case 97: return "F6"; case 98: return "F7"; case 100: return "F8"; case 101: return "F9"
        case 109: return "F10"; case 103: return "F11"; case 111: return "F12"
        case 105: return "F13"; case 107: return "F14"; case 113: return "F15"
        case 106: return "F16"; case 64: return "F17"; case 79: return "F18"; case 80: return "F19"; case 90: return "F20"
        case 49: return "Space"; case 36: return "Return"; case 48: return "Tab"; case 51: return "Delete"
        case 50: return "`"; case 33: return "["; case 30: return "]"
        case 0: return "A"; case 11: return "B"; case 8: return "C"; case 2: return "D"
        case 14: return "E"; case 3: return "F"; case 5: return "G"; case 4: return "H"
        case 34: return "I"; case 38: return "J"; case 40: return "K"; case 37: return "L"
        case 46: return "M"; case 45: return "N"; case 31: return "O"; case 35: return "P"
        case 12: return "Q"; case 15: return "R"; case 1: return "S"; case 17: return "T"
        case 32: return "U"; case 9: return "V"; case 13: return "W"; case 7: return "X"
        case 16: return "Y"; case 6: return "Z"
        case 18: return "1"; case 19: return "2"; case 20: return "3"; case 21: return "4"
        case 23: return "5"; case 22: return "6"; case 26: return "7"; case 28: return "8"
        case 25: return "9"; case 29: return "0"
        default: return "Key(\(code))"
        }
    }
}
