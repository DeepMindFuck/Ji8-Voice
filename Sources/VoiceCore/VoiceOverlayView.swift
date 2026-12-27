import SwiftUI

struct VoiceOverlayView: View {
    @ObservedObject var appState: VoiceAppState

    var body: some View {
        HStack(spacing: 10) {
            statusIndicator

            if let err = appState.errorNotice, !err.isEmpty {
                Text(err)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            } else if !appState.liveTranscript.isEmpty {
                Text(appState.liveTranscript)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: 448, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 6) {
                    Text(statusTitle)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    if appState.phase == .listening {
                        Text("·")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        Text("松开上屏")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
        .padding(.leading, 11)
        .padding(.trailing, 16)
        .frame(height: 42)
        .fixedSize(horizontal: true, vertical: true)
    }

    @ViewBuilder
    private var statusIndicator: some View {
        switch appState.phase {
        case .listening:
            SmoothPillOrbView(isActive: true)
                .frame(width: 24, height: 24)
        case .finalizing:
            ProgressView()
                .controlSize(.small)
                .frame(width: 20, height: 20)
        case .idle:
            if appState.errorNotice != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.orange)
                    .frame(width: 20, height: 20)
            } else {
                SmoothPillOrbView(isActive: false)
                    .frame(width: 22, height: 22)
            }
        }
    }

    private var statusTitle: String {
        switch appState.phase {
        case .listening:
            return "正在聆听"
        case .finalizing:
            return "正在上屏..."
        case .idle:
            return VoiceHostConfig.current.overlayReadyTitle
        }
    }
}

/// 60 FPS continuous-phase HomePod Siri orb driven by shared integrated phase (zero jitter/teleport).
private struct SmoothPillOrbView: View {
    @ObservedObject private var anim = OrbAnimationState.shared
    let isActive: Bool

    var body: some View {
        Canvas { context, size in
            let dim = min(size.width, size.height)
            context.withCGContext { cg in
                cg.saveGState()
                cg.translateBy(x: (size.width - dim) * 0.5, y: (size.height - dim) * 0.5)
                SiriOrbRenderer.drawColorHomePodOrb(
                    in: cg,
                    size: dim,
                    phase: isActive ? anim.phase : 0,
                    level: isActive ? anim.smoothLevel : 0,
                    isActive: isActive
                )
                cg.restoreGState()
            }
        }
    }
}
