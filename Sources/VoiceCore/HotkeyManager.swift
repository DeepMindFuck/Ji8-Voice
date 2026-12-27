import Foundation
import Cocoa

final class HotkeyManager {
    enum HotkeyEvent {
        case toggleRecording
        case startHoldRecording
        case stopHoldRecording
        case cancel
    }

    private static let replayMagicUserData: Int64 = 0x5342_564F // "SBVO"
    private static let leftBracketKeyCode: CGKeyCode = 33
    private static let dictationKeyCode: Int64 = 176
    private static let f5KeyCode: Int64 = 96

    var onHotkeyEvent: ((HotkeyEvent) -> Void)?
    var onTapStatusChanged: ((Bool, Int) -> Void)?

    private(set) var isEventTapActive: Bool = false
    private(set) var tapCreationFailedCount: Int = 0

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var accessibilityPollTimer: Timer?
    private var shouldConsumeEscape = false

    private var keyTriggerDown = false
    private var keyTriggerHoldTriggered = false
    private var keyTriggerOtherKeyPressed = false
    private var activeKeyTriggerCode: Int64 = -1
    private var keyTriggerWorkItem: DispatchWorkItem?
    private var lastToggleTime: TimeInterval = 0
    private let debounceInterval: TimeInterval = 0.22

    private var recModKeyCode: Int64 = -1
    private var recModOtherKeyPressed = false

    private var sideButtonDown = false
    private var sideButtonHoldTriggered = false
    private var activeButtonNumber: Int64 = 2
    private var sideButtonWorkItem: DispatchWorkItem?

    init() {}

    func start() {
        if tryCreateEventTap() { return }
        startPollingForEventTap()
    }

    func ensureEventTapActive() {
        if let tap = eventTap {
            if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            let enabled = CGEvent.tapIsEnabled(tap: tap)
            if isEventTapActive != enabled {
                isEventTapActive = enabled
                notifyTapStatus()
            }
            return
        }
        if tryCreateEventTap() {
            accessibilityPollTimer?.invalidate()
            accessibilityPollTimer = nil
        }
    }

    private func tryCreateEventTap() -> Bool {
        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: ji8EventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            isEventTapActive = false
            tapCreationFailedCount += 1
            notifyTapStatus()
            return false
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isEventTapActive = true
        tapCreationFailedCount = 0
        notifyTapStatus()
        return true
    }

    private func startPollingForEventTap() {
        accessibilityPollTimer?.invalidate()
        accessibilityPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.tryCreateEventTap() {
                self.accessibilityPollTimer?.invalidate()
                self.accessibilityPollTimer = nil
            }
        }
    }

    func stop() {
        accessibilityPollTimer?.invalidate()
        accessibilityPollTimer = nil

        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil

        resetAllStates()
        isEventTapActive = false
        tapCreationFailedCount = 0
        notifyTapStatus()
    }

    func setEscapeHandlingEnabled(_ enabled: Bool) {
        shouldConsumeEscape = enabled
    }

    private func resetTransientTriggerStates() {
        sideButtonWorkItem?.cancel()
        sideButtonWorkItem = nil
        keyTriggerWorkItem?.cancel()
        keyTriggerWorkItem = nil

        keyTriggerDown = false
        keyTriggerHoldTriggered = false
        keyTriggerOtherKeyPressed = false
        activeKeyTriggerCode = -1

        sideButtonDown = false
        sideButtonHoldTriggered = false
        activeButtonNumber = 2
    }

    private func resetAllStates() {
        resetTransientTriggerStates()
        recModKeyCode = -1
        recModOtherKeyPressed = false
        shouldConsumeEscape = false
        lastToggleTime = 0
    }

    private func notifyTapStatus() {
        let active = isEventTapActive
        let failures = tapCreationFailedCount
        DispatchQueue.main.async { [weak self] in
            self?.onTapStatusChanged?(active, failures)
        }
    }

    fileprivate func handleEvent(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            resetTransientTriggerStates()
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passRetained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == Self.replayMagicUserData {
            return Unmanaged.passRetained(event)
        }

        let cfg = TriggerSnapshotBox.shared.get()

        if cfg.isRecordingKeyboard { return handleKeyboardRecording(type, event) }
        if cfg.isRecordingMouse { return handleMouseRecording(type, event) }

        // Clicking left/right mouse while holding a modifier-only trigger (e.g. Right-⌘ + Click link)
        // must cancel pending voice trigger and pass through untouched.
        if type == .leftMouseDown || type == .rightMouseDown {
            if keyTriggerDown && isConfiguredModifierOnly(cfg) != nil {
                keyTriggerOtherKeyPressed = true
                keyTriggerWorkItem?.cancel()
                keyTriggerWorkItem = nil
            }
            return Unmanaged.passRetained(event)
        }

        if type == .otherMouseDown || type == .otherMouseUp || type == .otherMouseDragged {
            return handleOtherMouse(type, event, cfg: cfg)
        }
        if type == .flagsChanged { return handleFlagsChanged(event, cfg: cfg) }
        if type == .keyDown { return handleKeyDown(event, cfg: cfg) }
        if type == .keyUp { return handleKeyUp(event, cfg: cfg) }

        return Unmanaged.passRetained(event)
    }

    private func handleKeyboardRecording(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            recModOtherKeyPressed = true
            recModKeyCode = -1

            if keyCode == 53 {
                Task { @MainActor in TriggerSettings.shared.isRecordingKeyboard = false }
                return nil
            }
            let mods = event.flags.intersection(KeyCodeFormatter.relevantModifierMask).rawValue
            Task { @MainActor in
                TriggerSettings.shared.applyCapturedKeyboard(keyCode: keyCode, modifiersRaw: mods, isModifierOnly: false)
            }
            return nil
        }
        if type == .keyUp { return nil }
        if type == .flagsChanged {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if isModifierKeyDown(keyCode: keyCode, flags: event.flags) {
                recModKeyCode = keyCode
                recModOtherKeyPressed = false
            } else if recModKeyCode == keyCode && !recModOtherKeyPressed {
                let code = keyCode
                recModKeyCode = -1
                Task { @MainActor in
                    TriggerSettings.shared.applyCapturedKeyboard(keyCode: code, modifiersRaw: 0, isModifierOnly: true)
                }
            }
            return Unmanaged.passRetained(event)
        }
        return Unmanaged.passRetained(event)
    }

    private func handleMouseRecording(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .keyDown && event.getIntegerValueField(.keyboardEventKeycode) == 53 {
            Task { @MainActor in TriggerSettings.shared.isRecordingMouse = false }
            return nil
        }
        if type == .otherMouseDown {
            let btn = event.getIntegerValueField(.mouseEventButtonNumber)
            Task { @MainActor in TriggerSettings.shared.applyCapturedMouse(buttonNumber: btn) }
            return nil
        }
        if type == .otherMouseUp { return nil }
        return Unmanaged.passRetained(event)
    }

    private func isConfiguredModifierOnly(_ cfg: TriggerConfigSnapshot) -> Int64? {
        guard cfg.keyboardEnabled else { return nil }
        switch cfg.keyboardPreset {
        case .rightOption: return 61
        case .fnKey: return 63
        case .rightCommand: return 54
        case .dictationF5: return nil
        case .custom: return cfg.customKeyIsModifierOnly ? cfg.customKeyCode : nil
        }
    }

    private func matchesRegularKey(keyCode: Int64, flags: CGEventFlags, cfg: TriggerConfigSnapshot) -> Bool {
        guard cfg.keyboardEnabled else { return false }
        let mods = flags.intersection(KeyCodeFormatter.relevantModifierMask)
        switch cfg.keyboardPreset {
        case .dictationF5:
            return (keyCode == Self.dictationKeyCode || keyCode == Self.f5KeyCode) && mods.isEmpty
        case .custom:
            guard !cfg.customKeyIsModifierOnly else { return false }
            let target = CGEventFlags(rawValue: cfg.customKeyModifiersRaw).intersection(KeyCodeFormatter.relevantModifierMask)
            return keyCode == cfg.customKeyCode && mods == target
        default:
            return false
        }
    }

    private func isModifierKeyDown(keyCode: Int64, flags: CGEventFlags) -> Bool {
        switch keyCode {
        case 54, 55: return flags.contains(.maskCommand)
        case 56, 60: return flags.contains(.maskShift)
        case 58, 61: return flags.contains(.maskAlternate)
        case 59, 62: return flags.contains(.maskControl)
        case 63:     return flags.contains(.maskSecondaryFn)
        case 57:     return flags.contains(.maskAlphaShift)
        default:     return false
        }
    }

    private func handleFlagsChanged(_ event: CGEvent, cfg: TriggerConfigSnapshot) -> Unmanaged<CGEvent>? {
        guard let targetCode = isConfiguredModifierOnly(cfg) else {
            return Unmanaged.passRetained(event)
        }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if keyCode == targetCode {
            let down = isModifierKeyDown(keyCode: keyCode, flags: event.flags)
            if down && !keyTriggerDown {
                beginKeyboardDown(keyCode: keyCode, cfg: cfg)
            } else if !down && keyTriggerDown && activeKeyTriggerCode == keyCode {
                endKeyboardUp(cfg: cfg)
            }
        } else if keyTriggerDown {
            keyTriggerOtherKeyPressed = true
            keyTriggerWorkItem?.cancel()
            keyTriggerWorkItem = nil
        }
        return Unmanaged.passRetained(event)
    }

    private func handleKeyDown(_ event: CGEvent, cfg: TriggerConfigSnapshot) -> Unmanaged<CGEvent>? {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if keyCode == 53 && shouldConsumeEscape {
            onHotkeyEvent?(.cancel)
            return nil
        }
        if keyTriggerDown && isConfiguredModifierOnly(cfg) != nil {
            keyTriggerOtherKeyPressed = true
            keyTriggerWorkItem?.cancel()
            keyTriggerWorkItem = nil
            return Unmanaged.passRetained(event)
        }
        if matchesRegularKey(keyCode: keyCode, flags: event.flags, cfg: cfg) {
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 || keyTriggerDown {
                return nil
            }
            beginKeyboardDown(keyCode: keyCode, cfg: cfg)
            return nil
        }
        return Unmanaged.passRetained(event)
    }

    private func handleKeyUp(_ event: CGEvent, cfg: TriggerConfigSnapshot) -> Unmanaged<CGEvent>? {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if keyTriggerDown && activeKeyTriggerCode == keyCode && isConfiguredModifierOnly(cfg) == nil {
            endKeyboardUp(cfg: cfg)
            return nil
        }
        return Unmanaged.passRetained(event)
    }

    private func beginKeyboardDown(keyCode: Int64, cfg: TriggerConfigSnapshot) {
        keyTriggerDown = true
        keyTriggerHoldTriggered = false
        keyTriggerOtherKeyPressed = false
        activeKeyTriggerCode = keyCode
        keyTriggerWorkItem?.cancel()
        keyTriggerWorkItem = nil

        switch cfg.keyboardActionMode {
        case .holdOnly:
            let delay = isConfiguredModifierOnly(cfg) != nil ? cfg.holdThreshold : 0.0
            if delay <= 0.01 {
                keyTriggerHoldTriggered = true
                onHotkeyEvent?(.startHoldRecording)
            } else {
                let item = DispatchWorkItem { [weak self] in
                    guard let self = self, self.keyTriggerDown, !self.keyTriggerOtherKeyPressed else { return }
                    self.keyTriggerHoldTriggered = true
                    self.onHotkeyEvent?(.startHoldRecording)
                }
                keyTriggerWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            }
        case .smartDual:
            let item = DispatchWorkItem { [weak self] in
                guard let self = self, self.keyTriggerDown, !self.keyTriggerOtherKeyPressed else { return }
                self.keyTriggerHoldTriggered = true
                self.onHotkeyEvent?(.startHoldRecording)
            }
            keyTriggerWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + cfg.holdThreshold, execute: item)
        case .toggleOnly:
            break
        }
    }

    private func endKeyboardUp(cfg: TriggerConfigSnapshot) {
        keyTriggerWorkItem?.cancel()
        keyTriggerWorkItem = nil
        keyTriggerDown = false
        activeKeyTriggerCode = -1

        if keyTriggerHoldTriggered {
            keyTriggerHoldTriggered = false
            onHotkeyEvent?(.stopHoldRecording)
            return
        }
        guard !keyTriggerOtherKeyPressed else { return }
        if cfg.keyboardActionMode == .smartDual || cfg.keyboardActionMode == .toggleOnly {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastToggleTime > debounceInterval {
                lastToggleTime = now
                onHotkeyEvent?(.toggleRecording)
            }
        }
    }

    private func handleOtherMouse(_ type: CGEventType, _ event: CGEvent, cfg: TriggerConfigSnapshot) -> Unmanaged<CGEvent>? {
        guard cfg.mouseEnabled else { return Unmanaged.passRetained(event) }
        let btn = event.getIntegerValueField(.mouseEventButtonNumber)
        guard btn == cfg.mouseButtonNumber else { return Unmanaged.passRetained(event) }

        if type == .otherMouseDragged {
            return sideButtonDown ? nil : Unmanaged.passRetained(event)
        }
        if type == .otherMouseDown {
            sideButtonDown = true
            sideButtonHoldTriggered = false
            activeButtonNumber = btn
            sideButtonWorkItem?.cancel()
            sideButtonWorkItem = nil

            if cfg.mouseShortPressAction == .noneImmediateVoice {
                sideButtonHoldTriggered = true
                onHotkeyEvent?(.startHoldRecording)
            } else {
                let item = DispatchWorkItem { [weak self] in
                    guard let self = self, self.sideButtonDown else { return }
                    self.sideButtonHoldTriggered = true
                    self.onHotkeyEvent?(.startHoldRecording)
                }
                sideButtonWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + cfg.holdThreshold, execute: item)
            }
            return nil
        }
        if type == .otherMouseUp {
            // Pass through unmatched mouseUp cleanly so system/other apps never get stuck.
            guard sideButtonDown else { return Unmanaged.passRetained(event) }
            sideButtonWorkItem?.cancel()
            sideButtonWorkItem = nil
            sideButtonDown = false

            if sideButtonHoldTriggered {
                sideButtonHoldTriggered = false
                onHotkeyEvent?(.stopHoldRecording)
            } else {
                let action = cfg.mouseShortPressAction
                let loc = event.location
                let replayBtn = activeButtonNumber
                DispatchQueue.main.async {
                    switch action {
                    case .sendBackShortcut: self.sendBackShortcut()
                    case .replayOriginalButton: self.replayMouseButton(buttonNumber: replayBtn, location: loc)
                    case .noneImmediateVoice: break
                    }
                }
            }
            return nil
        }
        return Unmanaged.passRetained(event)
    }

    private func sendBackShortcut() {
        let src = CGEventSource(stateID: .hidSystemState)
        if let d = CGEvent(keyboardEventSource: src, virtualKey: Self.leftBracketKeyCode, keyDown: true) {
            d.flags = .maskCommand
            d.setIntegerValueField(.eventSourceUserData, value: Self.replayMagicUserData)
            d.post(tap: .cghidEventTap)
        }
        if let u = CGEvent(keyboardEventSource: src, virtualKey: Self.leftBracketKeyCode, keyDown: false) {
            u.flags = .maskCommand
            u.setIntegerValueField(.eventSourceUserData, value: Self.replayMagicUserData)
            u.post(tap: .cghidEventTap)
        }
    }

    private func replayMouseButton(buttonNumber: Int64, location: CGPoint) {
        let src = CGEventSource(stateID: .hidSystemState)
        let mb = CGMouseButton(rawValue: UInt32(buttonNumber)) ?? .center
        if let d = CGEvent(mouseEventSource: src, mouseType: .otherMouseDown, mouseCursorPosition: location, mouseButton: mb) {
            d.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
            d.setIntegerValueField(.eventSourceUserData, value: Self.replayMagicUserData)
            d.post(tap: .cghidEventTap)
        }
        if let u = CGEvent(mouseEventSource: src, mouseType: .otherMouseUp, mouseCursorPosition: location, mouseButton: mb) {
            u.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
            u.setIntegerValueField(.eventSourceUserData, value: Self.replayMagicUserData)
            u.post(tap: .cghidEventTap)
        }
    }
}

private func ji8EventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo = userInfo else { return Unmanaged.passRetained(event) }
    let manager = Unmanaged<HotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()
    return manager.handleEvent(proxy, type, event)
}
