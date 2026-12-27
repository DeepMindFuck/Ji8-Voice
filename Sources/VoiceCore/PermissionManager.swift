import Foundation
import AppKit
import AVFoundation
import Speech
import ServiceManagement
import Combine

enum AccessibilityState: Equatable {
    case granted
    case notGranted
    case staleSignatureNeedsReadd
}

@MainActor
final class PermissionManager: ObservableObject {
    static let shared = PermissionManager()

    @Published private(set) var accessibilityState: AccessibilityState = .notGranted
    @Published private(set) var isEventTapActive: Bool = false
    @Published private(set) var tapCreationFailedCount: Int = 0
    @Published private(set) var microphoneStatus: AVAuthorizationStatus = .notDetermined
    @Published private(set) var speechStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined
    @Published private(set) var dictationAvailable: Bool = true
    @Published private(set) var loginItemStatus: SMAppService.Status = .notRegistered
    @Published private(set) var peerAppRunning: Bool = false

    var onAccessibilityGranted: (() -> Void)?
    var onPermissionsChanged: (() -> Void)?

    private var refreshTimer: Timer?
    private var lastTrustedRaw: Bool = false
    private var isRefreshing: Bool = false

    private init() {
        let initialAX = AXIsProcessTrusted()
        self.lastTrustedRaw = initialAX
        self.accessibilityState = initialAX ? .granted : .notGranted
        self.microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        self.speechStatus = SFSpeechRecognizer.authorizationStatus()
        self.dictationAvailable = NativeSpeechClient.isOnDeviceDictationAvailable()
        self.loginItemStatus = SMAppService.mainApp.status
        self.peerAppRunning = Self.detectPeerAppRunning()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    var accessibilityGranted: Bool {
        accessibilityState == .granted
    }

    var allRequiredPermissionsGranted: Bool {
        accessibilityGranted && microphoneGranted && speechGranted && dictationAvailable
    }

    var microphoneGranted: Bool {
        microphoneStatus == .authorized
    }

    var speechGranted: Bool {
        speechStatus == .authorized
    }

    /// Updates live `CGEventTap` status reported by `HotkeyManager` so ad-hoc upgrade TCC
    /// false-positives (`AXIsProcessTrusted() == true` yet `tapCreate == nil`) are flagged accurately.
    func updateEventTapStatus(active: Bool, failedCount: Int) {
        let changed = (isEventTapActive != active) || (tapCreationFailedCount != failedCount)
        isEventTapActive = active
        tapCreationFailedCount = failedCount
        let nextState = computeAccessibilityState(rawTrusted: AXIsProcessTrusted(), tapActive: active, failedCount: failedCount)
        let stateChanged = accessibilityState != nextState
        if stateChanged {
            accessibilityState = nextState
        }
        if changed || stateChanged {
            onPermissionsChanged?()
        }
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let rawAX = AXIsProcessTrusted()
        let nextAXState = computeAccessibilityState(rawTrusted: rawAX, tapActive: isEventTapActive, failedCount: tapCreationFailedCount)
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        let speech = SFSpeechRecognizer.authorizationStatus()
        let dictAvail = NativeSpeechClient.isOnDeviceDictationAvailable()
        let login = SMAppService.mainApp.status
        let peerRunning = Self.detectPeerAppRunning()

        let becameGranted = rawAX && !lastTrustedRaw
        let anyChanged = (accessibilityState != nextAXState)
            || (microphoneStatus != mic)
            || (speechStatus != speech)
            || (dictationAvailable != dictAvail)
            || (loginItemStatus != login)
            || (peerAppRunning != peerRunning)
        lastTrustedRaw = rawAX

        if accessibilityState != nextAXState { accessibilityState = nextAXState }
        if microphoneStatus != mic { microphoneStatus = mic }
        if speechStatus != speech { speechStatus = speech }
        if dictationAvailable != dictAvail { dictationAvailable = dictAvail }
        if loginItemStatus != login { loginItemStatus = login }
        if peerAppRunning != peerRunning { peerAppRunning = peerRunning }

        if becameGranted {
            DispatchQueue.main.async { [weak self] in
                self?.onAccessibilityGranted?()
            }
        }
        if anyChanged {
            DispatchQueue.main.async { [weak self] in
                self?.onPermissionsChanged?()
            }
        }
    }

    func startLiveMonitoring() {
        stopLiveMonitoring()
        refresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func stopLiveMonitoring() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue(): true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openSystemSettings(anchor: "Privacy_Accessibility")
        refresh()
    }

    func openAccessibilitySettingsForReadd() {
        openSystemSettings(anchor: "Privacy_Accessibility")
    }

    func requestMicrophone() {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
        } else {
            openSystemSettings(anchor: "Privacy_Microphone")
        }
    }

    func requestSpeechRecognition() {
        let status = SFSpeechRecognizer.authorizationStatus()
        if status == .notDetermined {
            SFSpeechRecognizer.requestAuthorization { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
        } else {
            openSystemSettings(anchor: "Privacy_SpeechRecognition")
        }
    }

    func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    private func computeAccessibilityState(rawTrusted: Bool, tapActive: Bool, failedCount: Int) -> AccessibilityState {
        if !rawTrusted {
            return .notGranted
        }
        if !tapActive && failedCount >= 1 {
            return .staleSignatureNeedsReadd
        }
        return .granted
    }

    private static func detectPeerAppRunning() -> Bool {
        for peerID in VoiceHostConfig.current.peerBundleIDs where !peerID.isEmpty {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: peerID).isEmpty {
                return true
            }
        }
        return false
    }

    private func openSystemSettings(anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
