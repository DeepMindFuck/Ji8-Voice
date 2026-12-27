import Foundation
import AVFoundation
import Speech

/// Zero-config out-of-the-box Apple Silicon strictly on-device speech recognizer backed by macOS Speech framework.
/// - Hard-enforces `requiresOnDeviceRecognition = true` (never silently falls back to cloud dictation).
/// - Uses `.dictation` task hint + prefix-safe segment stitching with anti-duplication guard.
/// - Recovers cleanly if seamless restart encounters an unavailable recognizer (never stalls in `isRestarting = true`).
final class NativeSpeechClient {
    private let lock = NSLock()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var contextualTerms: [String] = []

    private var committedSegments: [String] = []
    private var currentSegment: String = ""
    private var currentSegmentStartTs: TimeInterval?
    private var activeTaskToken = UUID()
    private var isActive = false
    private var isStopping = false
    private var isRestarting = false

    private var lastTranscriptAt: TimeInterval = 0
    private var pendingBuffers: [AVAudioPCMBuffer] = []

    var onReady: (() -> Void)?
    var onTranscript: ((String) -> Void)?
    var onFinished: (() -> Void)?
    var onError: ((String) -> Void)?

    static func authorizationStatus() -> SFSpeechRecognizerAuthorizationStatus {
        SFSpeechRecognizer.authorizationStatus()
    }

    static func requestAuthorization(completion: @escaping (SFSpeechRecognizerAuthorizationStatus) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                completion(status)
            }
        }
    }

    static func isOnDeviceDictationAvailable() -> Bool {
        guard let rec = makeRecognizer() else { return false }
        return rec.isAvailable && rec.supportsOnDeviceRecognition
    }

    func start(contextualTerms: [String] = []) {
        cancel()

        guard let rec = Self.makeRecognizer(), rec.isAvailable else {
            Ji8VoiceLog.write("native.start unavailable")
            onError?("系统语音识别暂不可用，请在「系统设置 → 键盘」开启“听写”（无需开 Siri）")
            return
        }

        // Strict offline privacy guard: NEVER silently downgrade to cloud recognition.
        guard rec.supportsOnDeviceRecognition else {
            Ji8VoiceLog.write("native.start onDeviceUnsupported locale=\(rec.locale.identifier)")
            onError?("当前设备未启用 Apple 本地离线语音模型，请在「系统设置 → 键盘 → 听写」启用本地中文听写（绝不降级联网）")
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        self.recognizer = rec
        self.contextualTerms = Array(contextualTerms.prefix(50))
        self.committedSegments = []
        self.currentSegment = ""
        self.currentSegmentStartTs = nil
        self.pendingBuffers = []
        self.isActive = true
        self.isStopping = false
        self.isRestarting = false
        self.lastTranscriptAt = now
        lock.unlock()

        Ji8VoiceLog.write("native.start locale=\(rec.locale.identifier) onDevice=true terms=\(self.contextualTerms.count)")
        startNewSegment(using: rec)
        onReady?()
    }

    func appendAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let active = isActive && !isStopping
        if !active {
            lock.unlock()
            return
        }
        if let req = request, !isRestarting {
            lock.unlock()
            req.append(buffer)
        } else {
            if pendingBuffers.count < 32, let copy = Self.copyBuffer(buffer) {
                pendingBuffers.append(copy)
            }
            lock.unlock()
        }
    }

    func noteAudioLevel(_ level: Float) {
        _ = level
    }

    func finish() {
        lock.lock()
        guard isActive else {
            lock.unlock()
            return
        }
        isStopping = true
        let req = request
        let restarting = isRestarting
        let finalComposed = composedTranscriptLocked()
        lock.unlock()

        Ji8VoiceLog.write("native.finish restarting=\(restarting) committed=\(committedSegments.count) len=\(finalComposed.count)")
        if restarting || req == nil {
            if !finalComposed.isEmpty {
                onTranscript?(finalComposed)
            }
            onFinished?()
        } else {
            req?.endAudio()
        }
    }

    func cancel() {
        lock.lock()
        isActive = false
        isStopping = true
        isRestarting = false
        activeTaskToken = UUID()
        let oldReq = request
        let oldTask = task
        request = nil
        task = nil
        recognizer = nil
        committedSegments = []
        currentSegment = ""
        currentSegmentStartTs = nil
        pendingBuffers = []
        lock.unlock()

        oldReq?.endAudio()
        oldTask?.cancel()
    }

    private static func makeRecognizer() -> SFSpeechRecognizer? {
        SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
            ?? SFSpeechRecognizer(locale: Locale.current)
            ?? SFSpeechRecognizer()
    }

    private func startNewSegment(using rec: SFSpeechRecognizer) {
        guard rec.supportsOnDeviceRecognition else {
            lock.lock()
            isActive = false
            isRestarting = false
            pendingBuffers = []
            lock.unlock()
            onError?("本地离线语音模型不可用，已拒绝联网降级")
            return
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.taskHint = .dictation
        req.requiresOnDeviceRecognition = true

        let now = ProcessInfo.processInfo.systemUptime
        var bufferedToFlush: [AVAudioPCMBuffer] = []

        lock.lock()
        guard isActive, !isStopping else {
            lock.unlock()
            return
        }
        let terms = contextualTerms
        if !terms.isEmpty {
            req.contextualStrings = terms
        }
        let token = UUID()
        self.activeTaskToken = token
        self.recognizer = rec
        self.request = req
        self.currentSegment = ""
        self.currentSegmentStartTs = nil
        self.isRestarting = false
        self.lastTranscriptAt = now
        bufferedToFlush = self.pendingBuffers
        self.pendingBuffers = []
        lock.unlock()

        for buf in bufferedToFlush {
            req.append(buf)
        }

        let newTask = rec.recognitionTask(with: req) { [weak self] result, error in
            self?.handleTaskCallback(token: token, result: result, error: error)
        }

        lock.lock()
        if self.activeTaskToken == token && self.isActive {
            self.task = newTask
        } else {
            newTask.cancel()
        }
        lock.unlock()
    }

    private func scheduleSeamlessRestart(reason: String, oldReq: SFSpeechAudioBufferRecognitionRequest?, oldTask: SFSpeechRecognitionTask?) {
        Ji8VoiceLog.write("native.segmentRestart reason=\(reason)")
        oldReq?.endAudio()
        oldTask?.cancel()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let stillGoing = self.isActive && !self.isStopping
            self.lock.unlock()
            guard stillGoing else { return }

            if let freshRec = Self.makeRecognizer(), freshRec.isAvailable, freshRec.supportsOnDeviceRecognition {
                self.startNewSegment(using: freshRec)
            } else {
                // Prevent black-hole stall where `isRestarting` stays true forever.
                self.lock.lock()
                self.isRestarting = false
                self.isActive = false
                self.pendingBuffers = []
                let recoveredText = self.composedTranscriptLocked()
                self.lock.unlock()

                Ji8VoiceLog.write("native.segmentRestart recognizer unavailable; recoveredLen=\(recoveredText.count)")
                if !recoveredText.isEmpty {
                    self.onTranscript?(recoveredText)
                    self.onFinished?()
                } else {
                    self.onError?("本地离线语音识别服务暂时不可用，请重试")
                }
            }
        }
    }

    private func handleTaskCallback(token: UUID, result: SFSpeechRecognitionResult?, error: Error?) {
        var emitText: String?
        var shouldFinish = false
        var restartReason: String?
        var oldReqForRestart: SFSpeechAudioBufferRecognitionRequest?
        var oldTaskForRestart: SFSpeechRecognitionTask?
        var fatalErrorMessage: String?
        let now = ProcessInfo.processInfo.systemUptime

        lock.lock()
        guard isActive, token == activeTaskToken else {
            lock.unlock()
            return
        }

        if let result {
            let best = result.bestTranscription
            let text = best.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
            let firstSegTs = best.segments.first?.timestamp

            if text.isEmpty {
                if !currentSegment.isEmpty {
                    Ji8VoiceLog.write("native.emptyBufferReset prevLen=\(currentSegment.count)")
                    commitCurrentSegmentLocked()
                    emitText = composedTranscriptLocked()
                }
            } else {
                // Note: Apple Speech reports segment timestamp = 0.0 on partial frames and only fills
                // real timestamps on finalization! Never treat 0.0 -> realTs as a new utterance.
                let isSameSentenceRefinement = Self.isLikelySameUtterance(currentSegment, text)
                var isSilentReset = false
                var resetReason = ""

                if !currentSegment.isEmpty && !isSameSentenceRefinement {
                    if let prevTs = currentSegmentStartTs, let newTs = firstSegTs,
                       prevTs > 0.05, newTs - prevTs >= 1.2 {
                        isSilentReset = true
                        resetReason = String(format: "tsJump_%.2f_to_%.2f", prevTs, newTs)
                    } else if currentSegment.count >= 4,
                              text.count <= max(2, currentSegment.count - 3) {
                        isSilentReset = true
                        resetReason = "lenDrop_\(currentSegment.count)_to_\(text.count)"
                    } else if currentSegment.count >= 6,
                              (now - lastTranscriptAt) >= 0.8,
                              text.count < currentSegment.count {
                        isSilentReset = true
                        resetReason = "pauseRewrite_\(currentSegment.count)_to_\(text.count)"
                    }
                }

                if isSilentReset {
                    Ji8VoiceLog.write("native.silentResetDetected reason=\(resetReason)")
                    commitCurrentSegmentLocked()
                }

                if let ts = firstSegTs, ts > 0.05 {
                    if currentSegmentStartTs == nil || isSilentReset {
                        currentSegmentStartTs = ts
                    }
                }

                currentSegment = text
                lastTranscriptAt = now
                emitText = composedTranscriptLocked()
            }

            if result.isFinal {
                if isStopping {
                    commitCurrentSegmentLocked()
                    emitText = composedTranscriptLocked()
                    shouldFinish = true
                } else {
                    commitCurrentSegmentLocked()
                    emitText = composedTranscriptLocked()
                    isRestarting = true
                    activeTaskToken = UUID()
                    oldReqForRestart = request
                    oldTaskForRestart = task
                    request = nil
                    task = nil
                    restartReason = "isFinal_while_holding"
                }
            }
        }

        if let error, !shouldFinish, restartReason == nil {
            let ns = error as NSError
            Ji8VoiceLog.write("native.callbackError domain=\(ns.domain) code=\(ns.code) stopping=\(isStopping) desc=\(ns.localizedDescription)")
            if isStopping {
                commitCurrentSegmentLocked()
                emitText = composedTranscriptLocked()
                shouldFinish = true
            } else if Self.isFatalConfigError(error) {
                isActive = false
                fatalErrorMessage = Self.friendlyErrorMessage(error)
            } else {
                commitCurrentSegmentLocked()
                emitText = composedTranscriptLocked()
                isRestarting = true
                activeTaskToken = UUID()
                oldReqForRestart = request
                oldTaskForRestart = task
                request = nil
                task = nil
                restartReason = "error_\(ns.code)"
            }
        }
        lock.unlock()

        if let emitText, !emitText.isEmpty {
            onTranscript?(emitText)
        }

        if shouldFinish {
            onFinished?()
            return
        }

        if let fatalErrorMessage {
            onError?(fatalErrorMessage)
            return
        }

        if let restartReason {
            scheduleSeamlessRestart(reason: restartReason, oldReq: oldReqForRestart, oldTask: oldTaskForRestart)
        }
    }

    private func commitCurrentSegmentLocked() {
        let trimmed = currentSegment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if let last = committedSegments.last, Self.isLikelySameUtterance(last, trimmed) {
                committedSegments[committedSegments.count - 1] = trimmed
            } else {
                committedSegments.append(trimmed)
            }
        }
        currentSegment = ""
        currentSegmentStartTs = nil
    }

    private func composedTranscriptLocked() -> String {
        var parts = committedSegments
        let cur = currentSegment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cur.isEmpty {
            if let last = parts.last, Self.isLikelySameUtterance(last, cur) {
                parts[parts.count - 1] = cur
            } else {
                parts.append(cur)
            }
        }
        return parts.joined()
    }

    /// Returns true if two strings represent progressive refinement/finalization of the same utterance.
    static func isLikelySameUtterance(_ older: String, _ newer: String) -> Bool {
        let a = older.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = newer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b || b.hasPrefix(a) || a.hasPrefix(b) { return true }

        let ac = Array(a)
        let bc = Array(b)
        let headLen = min(4, min(ac.count, bc.count))
        var headMatches = 0
        for i in 0..<headLen where ac[i] == bc[i] {
            headMatches += 1
        }
        if headLen >= 2 && headMatches >= 2 {
            return true
        }

        let minLen = min(ac.count, bc.count)
        let maxLen = max(ac.count, bc.count)
        if minLen >= 6 && Double(minLen) / Double(maxLen) >= 0.7 {
            let setA = Set(ac)
            let common = bc.filter { setA.contains($0) }.count
            if Double(common) / Double(maxLen) >= 0.65 {
                return true
            }
        }
        return false
    }

    private static func copyBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else {
            return nil
        }
        copy.frameLength = buffer.frameLength
        let chCount = Int(buffer.format.channelCount)
        if let src = buffer.floatChannelData, let dst = copy.floatChannelData {
            let bytes = Int(buffer.frameLength) * MemoryLayout<Float>.size
            for ch in 0..<chCount {
                memcpy(dst[ch], src[ch], bytes)
            }
            return copy
        }
        return nil
    }

    private static func isFatalConfigError(_ error: Error) -> Bool {
        let lower = error.localizedDescription.lowercased()
        return lower.contains("siri")
            || lower.contains("dictation")
            || lower.contains("not authorized")
            || lower.contains("permission")
            || lower.contains("denied")
            || lower.contains("on-device")
    }

    private static func friendlyErrorMessage(_ error: Error) -> String {
        let msg = error.localizedDescription
        let lower = msg.lowercased()
        if lower.contains("siri") || lower.contains("dictation") || lower.contains("on-device") {
            return "请在「系统设置 → 键盘」开启“听写”（无需开 Siri，快捷键可设关闭）"
        }
        return msg
    }
}
