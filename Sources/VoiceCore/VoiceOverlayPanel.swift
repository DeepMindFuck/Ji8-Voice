import Cocoa
import SwiftUI

/// Non-activating floating capsule overlay using native macOS Liquid Glass (NSGlassEffectView) on macOS 26+.
@MainActor
final class VoiceOverlayPanel: NSPanel {
    private let hostingView: NSHostingView<VoiceOverlayView>
    private static let pillHeight: CGFloat = 42

    init(appState: VoiceAppState) {
        self.hostingView = NSHostingView(rootView: VoiceOverlayView(appState: appState))

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: Self.pillHeight),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.ignoresMouseEvents = true
        self.hidesOnDeactivate = false
        self.animationBehavior = .utilityWindow

        let container = buildGlassContainer(wrapping: hostingView)
        self.contentView = container
    }

    private func buildGlassContainer(wrapping child: NSView) -> NSView {
        let radius = Self.pillHeight * 0.5
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: 220, height: Self.pillHeight))
            glass.style = .regular
            glass.cornerRadius = radius
            glass.autoresizingMask = [.width, .height]
            child.translatesAutoresizingMaskIntoConstraints = false
            glass.contentView = child
            return glass
        } else {
            let visual = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 220, height: Self.pillHeight))
            visual.material = .hudWindow
            visual.blendingMode = .behindWindow
            visual.state = .active
            visual.wantsLayer = true
            visual.layer?.cornerRadius = radius
            visual.layer?.masksToBounds = true
            visual.autoresizingMask = [.width, .height]

            child.translatesAutoresizingMaskIntoConstraints = false
            visual.addSubview(child)
            NSLayoutConstraint.activate([
                child.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
                child.trailingAnchor.constraint(equalTo: visual.trailingAnchor),
                child.topAnchor.constraint(equalTo: visual.topAnchor),
                child.bottomAnchor.constraint(equalTo: visual.bottomAnchor),
            ])
            return visual
        }
    }

    func showCenteredNearBottom() {
        updateSizeAndPosition()
        orderFrontRegardless()
    }

    func updateSizeAndPosition() {
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let width = min(max(ceil(fitting.width), 176), 520)
        let height = Self.pillHeight

        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        if let screen = targetScreen {
            let visible = screen.visibleFrame
            let x = round(visible.midX - width / 2)
            let y = round(visible.minY + 72)
            setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        } else {
            setContentSize(NSSize(width: width, height: height))
        }
    }

    func hidePanel() {
        orderOut(nil)
    }
}
