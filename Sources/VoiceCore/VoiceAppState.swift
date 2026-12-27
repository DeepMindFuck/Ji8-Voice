import Foundation
import Combine

enum DictationPhase {
    case idle
    case listening
    case finalizing
}

@MainActor
final class VoiceAppState: ObservableObject {
    static let shared = VoiceAppState()

    @Published var phase: DictationPhase = .idle
    @Published var liveTranscript: String = ""
    @Published var audioLevel: Float = 0.0
    @Published var errorNotice: String?

    var isBusy: Bool {
        phase != .idle
    }

    func reset() {
        phase = .idle
        liveTranscript = ""
        audioLevel = 0.0
        errorNotice = nil
    }
}
