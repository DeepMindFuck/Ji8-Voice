import Foundation
import AVFoundation
import Accelerate

/// Zero-copy microphone capture via AVAudioEngine + Apple Silicon Accelerate/vDSP SIMD RMS metering.
/// - Destroys AVAudioEngine completely when idle (zero mic hold / zero Bluetooth HFP downgrade).
/// - Listens to `AVAudioEngineConfigurationChange` so Bluetooth headset / mic hot-plugging recovers cleanly.
final class AudioEngine {
    private let stateLock = NSLock()
    private var engine: AVAudioEngine?
    private var configObserver: NSObjectProtocol?
    private var capturing = false
    private var isRestartingConfig = false

    var onRawAudioBuffer: ((AVAudioPCMBuffer) -> Void)?
    var onAudioLevel: ((Float) -> Void)?
    var onError: ((String) -> Void)?

    func start() throws {
        stateLock.lock()
        if capturing {
            stateLock.unlock()
            return
        }
        stateLock.unlock()

        try startEngineInternal()
    }

    func stop() {
        stateLock.lock()
        let wasCapturing = capturing
        let oldEngine = engine
        let oldObserver = configObserver
        capturing = false
        isRestartingConfig = false
        engine = nil
        configObserver = nil
        stateLock.unlock()

        if let oldObserver {
            NotificationCenter.default.removeObserver(oldObserver)
        }
        if wasCapturing || oldEngine != nil {
            oldEngine?.inputNode.removeTap(onBus: 0)
            oldEngine?.stop()
        }
    }

    private func startEngineInternal() throws {
        let audioEngine = AVAudioEngine()
        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.inputFormat(forBus: 0)

        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(
                domain: "org.ji8.voice.audio",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "未检测到可用麦克风输入设备"]
            )
        }

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            self?.emit(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()

        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: nil
        ) { [weak self] _ in
            self?.handleConfigurationChange()
        }

        stateLock.lock()
        self.engine = audioEngine
        self.configObserver = observer
        self.capturing = true
        self.isRestartingConfig = false
        stateLock.unlock()
    }

    private func handleConfigurationChange() {
        stateLock.lock()
        guard capturing, !isRestartingConfig else {
            stateLock.unlock()
            return
        }
        isRestartingConfig = true
        let oldEngine = engine
        let oldObserver = configObserver
        engine = nil
        configObserver = nil
        stateLock.unlock()

        Ji8VoiceLog.write("audio.configChange detected, rebuilding AVAudioEngine")
        if let oldObserver {
            NotificationCenter.default.removeObserver(oldObserver)
        }
        oldEngine?.inputNode.removeTap(onBus: 0)
        oldEngine?.stop()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let stillActive = self.capturing
            self.stateLock.unlock()
            guard stillActive else { return }

            do {
                try self.startEngineInternal()
                Ji8VoiceLog.write("audio.configChange recovered")
            } catch {
                Ji8VoiceLog.write("audio.configChange recovery failed=\(error.localizedDescription)")
                self.stop()
                self.onError?("音频设备切换后重启失败：\(error.localizedDescription)")
            }
        }
    }

    private func emit(_ inputBuffer: AVAudioPCMBuffer) {
        onRawAudioBuffer?(inputBuffer)

        if let levelCallback = onAudioLevel,
           let rawFloats = inputBuffer.floatChannelData?[0] {
            let n = vDSP_Length(inputBuffer.frameLength)
            if n > 0 {
                var rms: Float = 0
                vDSP_rmsqv(rawFloats, 1, &rms, n)
                let normalized = max(0.0, min(1.0, pow(rms / 0.14, 0.55)))
                levelCallback(normalized)
            }
        }
    }
}
