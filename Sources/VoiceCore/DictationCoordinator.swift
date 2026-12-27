import Foundation
import AppKit
import AVFoundation
import Speech

@MainActor
final class DictationCoordinator {
    let appState = VoiceAppState.shared
    let settings = TriggerSettings.shared
    let permissions = PermissionManager.shared
    let memoryStore = VoiceMemoryStore.shared
    let statsStore = VoiceStatsStore.shared

    let hotkeyManager = HotkeyManager()
    let audioEngine = AudioEngine()
    let nativeSpeechClient = NativeSpeechClient()
    private var overlayPanel: VoiceOverlayPanel?

    var onRequestOpenSettings: ((VoiceSettingsTab) -> Void)?
    var onStateChanged: (() -> Void)?
    var onDictationActivityChanged: ((Bool) -> Void)?

    private var finalizeWork: DispatchWorkItem?
    private var noticeHideWork: DispatchWorkItem?
    private var activeSessionID = UUID()
    private var isStarted = false
    private var hasEmittedStartPhase = false

    init() {}

    private func ensureOverlayPanel() -> VoiceOverlayPanel {
        if let existing = overlayPanel {
            return existing
        }
        let panel = VoiceOverlayPanel(appState: appState)
        overlayPanel = panel
        return panel
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        hotkeyManager.onHotkeyEvent = { [weak self] event in
            Task { @MainActor in
                self?.handleHotkeyEvent(event)
            }
        }
        hotkeyManager.onTapStatusChanged = { [weak self] active, failedCount in
            Task { @MainActor in
                self?.permissions.updateEventTapStatus(active: active, failedCount: failedCount)
                self?.onStateChanged?()
            }
        }

        permissions.onAccessibilityGranted = { [weak self] in
            self?.hotkeyManager.ensureEventTapActive()
            self?.onStateChanged?()
        }

        hotkeyManager.start()
        permissions.refresh()
    }

    func stop() {
        guard isStarted else {
            hotkeyManager.stop()
            return
        }
        isStarted = false
        noticeHideWork?.cancel()
        noticeHideWork = nil
        cancelDictation()
        memoryStore.stopObservingEdit()
        hotkeyManager.onHotkeyEvent = nil
        hotkeyManager.onTapStatusChanged = nil
        hotkeyManager.stop()
        overlayPanel?.hidePanel()
        overlayPanel = nil
    }

    func retryEventTap() {
        hotkeyManager.stop()
        if isStarted {
            hotkeyManager.start()
        }
        permissions.refresh()
    }

    private func handleHotkeyEvent(_ event: HotkeyManager.HotkeyEvent) {
        Ji8VoiceLog.write("hotkey.event=\(event) phase=\(appState.phase)")
        switch event {
        case .toggleRecording:
            if appState.isBusy {
                if appState.phase == .listening {
                    finishDictation()
                }
            } else {
                beginDictation()
            }
        case .startHoldRecording:
            if !appState.isBusy {
                beginDictation()
            }
        case .stopHoldRecording:
            if appState.phase == .listening {
                finishDictation()
            }
        case .cancel:
            if appState.isBusy {
                cancelDictation()
            }
        }
    }

    private func beginDictation() {
        memoryStore.stopObservingEdit()
        memoryStore.prewarmAccessibilityOnFrontmostApp()
        noticeHideWork?.cancel()
        noticeHideWork = nil
        finalizeWork?.cancel()
        finalizeWork = nil

        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus == .notDetermined {
            permissions.requestMicrophone()
            showTransientNotice("请先允许麦克风访问权限")
            return
        } else if micStatus != .authorized {
            showTransientNotice("未授予麦克风权限")
            onRequestOpenSettings?(.permissionsAndMemory)
            return
        }

        let speechStatus = NativeSpeechClient.authorizationStatus()
        if speechStatus == .notDetermined {
            NativeSpeechClient.requestAuthorization { [weak self] newStatus in
                if newStatus != .authorized {
                    self?.showTransientNotice("请先在设置中授予「语音识别与听写」权限", duration: 2.6)
                }
            }
            showTransientNotice("请先允许系统语音识别权限")
            return
        } else if speechStatus != .authorized {
            showTransientNotice("未授予系统语音识别权限，请在设置中开启", duration: 2.6)
            onRequestOpenSettings?(.permissionsAndMemory)
            return
        }

        let sid = UUID()
        activeSessionID = sid

        appState.errorNotice = nil
        appState.liveTranscript = ""
        appState.audioLevel = 0.0
        appState.phase = .listening
        hotkeyManager.setEscapeHandlingEnabled(true)
        hasEmittedStartPhase = true
        VoiceHostConfig.current.onRecordingPhaseChanged?(.start)
        onDictationActivityChanged?(true)
        ensureOverlayPanel().showCenteredNearBottom()

        nativeSpeechClient.onReady = nil
        nativeSpeechClient.onTranscript = { [weak self] text in
            Task { @MainActor in
                guard let self, self.activeSessionID == sid else { return }
                self.appState.liveTranscript = text
                self.overlayPanel?.updateSizeAndPosition()
            }
        }
        nativeSpeechClient.onFinished = { [weak self] in
            Task { @MainActor in
                guard let self, self.activeSessionID == sid, self.appState.phase == .finalizing || self.appState.phase == .listening else { return }
                self.commitAndReset()
            }
        }
        nativeSpeechClient.onError = { [weak self] message in
            Task { @MainActor in
                guard let self, self.activeSessionID == sid else { return }
                Ji8VoiceLog.write("native.onError phase=\(self.appState.phase) msg=\(message)")
                if !self.appState.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.commitAndReset()
                    return
                }
                self.teardownSession()
                self.showTransientNotice(message, duration: 2.8)
            }
        }

        audioEngine.onRawAudioBuffer = { [weak self] buffer in
            self?.nativeSpeechClient.appendAudioBuffer(buffer)
        }
        audioEngine.onAudioLevel = { [weak self] level in
            Task { @MainActor in
                guard let self, self.activeSessionID == sid else { return }
                self.appState.audioLevel = level
            }
        }
        audioEngine.onError = { [weak self] message in
            Task { @MainActor in
                guard let self, self.activeSessionID == sid else { return }
                if !self.appState.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.commitAndReset()
                    return
                }
                self.teardownSession()
                self.showTransientNotice(message, duration: 2.6)
            }
        }

        nativeSpeechClient.start(contextualTerms: memoryStore.preferredVocabulary)
        // If nativeSpeechClient.start failed synchronously (e.g. offline model missing), activeSessionID already changed.
        guard self.activeSessionID == sid else { return }

        do {
            try audioEngine.start()
        } catch {
            teardownSession()
            showTransientNotice(error.localizedDescription, duration: 2.2)
        }
    }

    private func finishDictation() {
        guard appState.phase == .listening else { return }
        let sid = activeSessionID

        audioEngine.stop()
        appState.phase = .finalizing
        overlayPanel?.updateSizeAndPosition()
        nativeSpeechClient.finish()

        // 1.1s tail safety window ensures the last Chinese word from on-device Neural Engine never clips.
        let finalize = DispatchWorkItem { [weak self] in
            guard let self, self.activeSessionID == sid, self.appState.phase == .finalizing else { return }
            self.commitAndReset()
        }
        finalizeWork = finalize
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: finalize)
    }

    private func commitAndReset() {
        let rawText = appState.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawText.isEmpty else {
            teardownSession()
            return
        }

        // Notify host immediately before paste so Squirrel can cleanly drop/commit active preedit.
        VoiceHostConfig.current.onRecordingPhaseChanged?(.commit)
        teardownSession()

        let finalText = memoryStore.applyKnownCorrections(to: rawText)
        memoryStore.recordFinalUtterance(finalText)

        // Persists atomically off-main, refreshes `VoiceStatsStore`, and then notifies
        // `VoiceHostConfig.current.onVoiceCharsCommitted` on `@MainActor`.
        statsStore.recordUtterance(text: finalText)

        TextInjector.paste(finalText, restoreClipboard: settings.restoreClipboardAfterPaste)
        memoryStore.beginObservingEdit(injectedText: finalText)
    }

    private func cancelDictation() {
        teardownSession()
    }

    private func teardownSession() {
        let wasActive = hasEmittedStartPhase
        hasEmittedStartPhase = false
        activeSessionID = UUID()
        finalizeWork?.cancel()
        finalizeWork = nil
        audioEngine.stop()
        audioEngine.onRawAudioBuffer = nil
        audioEngine.onAudioLevel = nil
        audioEngine.onError = nil
        nativeSpeechClient.cancel()
        hotkeyManager.setEscapeHandlingEnabled(false)
        appState.reset()
        onDictationActivityChanged?(false)
        overlayPanel?.hidePanel()
        if wasActive {
            VoiceHostConfig.current.onRecordingPhaseChanged?(.end)
        }
    }

    private func showTransientNotice(_ message: String, duration: TimeInterval = 2.0) {
        noticeHideWork?.cancel()
        appState.phase = .idle
        appState.liveTranscript = ""
        appState.errorNotice = message
        ensureOverlayPanel().showCenteredNearBottom()

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.appState.phase == .idle else { return }
            self.appState.errorNotice = nil
            self.overlayPanel?.hidePanel()
        }
        noticeHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
