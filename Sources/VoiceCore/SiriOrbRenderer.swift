import Cocoa
import SwiftUI
import Combine

/// Dedicated 60 FPS animation state observed exclusively by the floating pill orb (zero redraws in Settings).
@MainActor
final class OrbAnimationState: ObservableObject {
    static let shared = OrbAnimationState()
    @Published var phase: CGFloat = 0.0
    @Published var smoothLevel: CGFloat = 0.0
}

/// Pure CoreGraphics HomePod / Siri luminous glass orb renderer.
/// - Idle: zero-CPU crisp static orb matching macOS 27 menu bar HIG (18×18 pt @2x Retina).
/// - Active: real-time voice-level reactive aurora swirl with cached color space & reusable scratch buffer.
enum SiriOrbRenderer {
    private static let deviceRGB = CGColorSpaceCreateDeviceRGB()

    @MainActor
    private static let scratchMenuBarContext: CGContext? = {
        let pxSize = 36
        let ctx = CGContext(
            data: nil,
            width: pxSize,
            height: pxSize,
            bitsPerComponent: 8,
            bytesPerRow: pxSize * 4,
            space: deviceRGB,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        ctx?.setAllowsAntialiasing(true)
        ctx?.setShouldAntialias(true)
        ctx?.interpolationQuality = .high
        return ctx
    }()

    /// Renders an 18×18 pt (36×36 px Retina) menu bar icon image cleanly reusing a single 36×36 scratch buffer.
    @MainActor
    static func renderMenuBarIcon(
        style: MenuBarIconStyle,
        phase: CGFloat,
        level: CGFloat,
        isActive: Bool
    ) -> NSImage {
        let ptSize: CGFloat = 18
        let pxSize = 36

        guard let cg = scratchMenuBarContext else {
            return NSImage(size: NSSize(width: ptSize, height: ptSize))
        }

        cg.clear(CGRect(x: 0, y: 0, width: pxSize, height: pxSize))

        if style == .color {
            drawColorHomePodOrb(in: cg, size: CGFloat(pxSize), phase: phase, level: level, isActive: isActive)
        } else {
            drawMonochromeTemplateOrb(in: cg, size: CGFloat(pxSize), phase: phase, level: level, isActive: isActive)
        }

        guard let cgImage = cg.makeImage() else {
            return NSImage(size: NSSize(width: ptSize, height: ptSize))
        }

        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(width: ptSize, height: ptSize)

        let image = NSImage(size: NSSize(width: ptSize, height: ptSize))
        image.addRepresentation(rep)
        image.size = NSSize(width: ptSize, height: ptSize)
        image.isTemplate = (style == .monochrome)
        return image
    }

    /// Rich saturated HomePod / Apple Siri glowing glass orb with real-time loudness color morphing.
    static func drawColorHomePodOrb(
        in cg: CGContext,
        size: CGFloat,
        phase: CGFloat,
        level: CGFloat,
        isActive: Bool
    ) {
        let clamped = max(0, min(1, level))
        let cs = deviceRGB
        let center = CGPoint(x: size * 0.5, y: size * 0.5)
        let pulseBoost: CGFloat = isActive ? (clamped * 0.04) : 0
        let radius = size * (0.435 + pulseBoost)
        let orbRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        cg.saveGState()

        // 1. Subtle outer luminous aura when actively speaking
        if isActive && clamped > 0.08 {
            let haloAlpha = min(0.55, 0.14 + clamped * 0.42)
            let haloGrad = CGGradient(
                colorsSpace: cs,
                colors: [
                    CGColor(red: 0.95, green: 0.25, blue: 0.72, alpha: haloAlpha),
                    CGColor(red: 0.25, green: 0.58, blue: 1.00, alpha: haloAlpha * 0.45),
                    CGColor(red: 0.25, green: 0.58, blue: 1.00, alpha: 0.0),
                ] as CFArray,
                locations: [0.58, 0.84, 1.0]
            )!
            cg.drawRadialGradient(
                haloGrad,
                startCenter: center, startRadius: radius * 0.78,
                endCenter: center, endRadius: size * 0.50,
                options: []
            )
        }

        // 2. Clip to glass sphere
        let clipPath = CGPath(ellipseIn: orbRect, transform: nil)
        cg.addPath(clipPath)
        cg.clip()

        // Rich saturated HomePod base gradient:
        // Idle / Quiet: lush orchid-violet -> cobalt-blue (matches Apple Siri orb)
        // Speaking Loud: shifts dynamically toward fiery rose-magenta + vivid teal-cyan!
        let energy = isActive ? clamped : 0.0
        let topColor = CGColor(
            red: 0.66 + energy * 0.30,
            green: 0.24 + energy * 0.04,
            blue: 0.96 - energy * 0.20,
            alpha: 1.0
        )
        let midColor = CGColor(
            red: 0.44 + energy * 0.22,
            green: 0.22 + energy * 0.18,
            blue: 0.92 - energy * 0.08,
            alpha: 1.0
        )
        let botColor = CGColor(
            red: 0.14 - energy * 0.04,
            green: 0.48 + energy * 0.36,
            blue: 0.98,
            alpha: 1.0
        )
        let baseGrad = CGGradient(
            colorsSpace: cs,
            colors: [topColor, midColor, botColor] as CFArray,
            locations: [0.0, 0.52, 1.0]
        )!
        cg.drawLinearGradient(
            baseGrad,
            start: CGPoint(x: center.x - radius * 0.35, y: center.y + radius),
            end: CGPoint(x: center.x + radius * 0.45, y: center.y - radius),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        // 3. Saturated swirling aurora plasma lobes (normal alpha blend preserves deep rich HomePod colors!)
        let orbitR = radius * (isActive ? (0.44 + energy * 0.14) : 0.48)
        let a1 = phase * 1.05
        let a2 = -phase * 1.30 + 2.1
        let a3 = phase * 0.90 + 4.1

        // Lobe A (Left-mid): Warm Coral-Pink -> Hot Neon Rose when loud
        let p1 = CGPoint(
            x: center.x + cos(a1 + 3.05) * orbitR,
            y: center.y + sin(a1 + 3.05) * orbitR
        )
        let lobe1 = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: 1.00, green: 0.42 - energy * 0.16, blue: 0.56 + energy * 0.06, alpha: 0.92),
                CGColor(red: 0.96, green: 0.32, blue: 0.76, alpha: 0.52),
                CGColor(red: 0.96, green: 0.32, blue: 0.76, alpha: 0.0),
            ] as CFArray,
            locations: [0.0, 0.52, 1.0]
        )!
        cg.drawRadialGradient(
            lobe1,
            startCenter: p1, startRadius: 0,
            endCenter: p1, endRadius: radius * (0.86 + energy * 0.22),
            options: []
        )

        // Lobe B (Top): Vivid Apple Orchid-Magenta
        let p2 = CGPoint(
            x: center.x + cos(a2 + 1.45) * orbitR * 0.92,
            y: center.y + sin(a2 + 1.45) * orbitR * 0.92
        )
        let lobe2 = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: 0.80 + energy * 0.18, green: 0.24, blue: 1.00 - energy * 0.14, alpha: 0.85),
                CGColor(red: 0.62, green: 0.20, blue: 0.96, alpha: 0.35),
                CGColor(red: 0.62, green: 0.20, blue: 0.96, alpha: 0.0),
            ] as CFArray,
            locations: [0.0, 0.55, 1.0]
        )!
        cg.drawRadialGradient(
            lobe2,
            startCenter: p2, startRadius: 0,
            endCenter: p2, endRadius: radius * (0.82 + energy * 0.18),
            options: []
        )

        // Lobe C (Bottom-right): Electric Sky-Cyan / Aqua (surges neon turquoise-blue on speech peaks!)
        let p3 = CGPoint(
            x: center.x + cos(a3 - 0.78) * orbitR * 1.02,
            y: center.y + sin(a3 - 0.78) * orbitR * 1.02
        )
        let lobe3 = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: 0.10, green: 0.68 + energy * 0.28, blue: 1.00, alpha: 0.90),
                CGColor(red: 0.16, green: 0.46, blue: 1.00, alpha: 0.48),
                CGColor(red: 0.16, green: 0.46, blue: 1.00, alpha: 0.0),
            ] as CFArray,
            locations: [0.0, 0.55, 1.0]
        )!
        cg.drawRadialGradient(
            lobe3,
            startCenter: p3, startRadius: 0,
            endCenter: p3, endRadius: radius * (0.84 + energy * 0.22),
            options: []
        )

        // Lobe D (Active voice ribbon / HomePod glowing energy core — rises vividly with loudness!)
        if isActive {
            cg.saveGState()
            cg.setBlendMode(.screen)
            let coreCenter = CGPoint(
                x: center.x + sin(phase * 2.2) * radius * 0.22 * (0.3 + energy * 0.7),
                y: center.y + cos(phase * 1.8) * radius * 0.18 * (0.3 + energy * 0.7)
            )
            // Color shifts from cool cyan-lavender (soft) -> hot coral-gold-pink (loud)!
            let coreGrad = CGGradient(
                colorsSpace: cs,
                colors: [
                    CGColor(red: 1.0, green: 0.88 - energy * 0.18, blue: 0.96 - energy * 0.35, alpha: 0.32 + energy * 0.58),
                    CGColor(red: 1.0, green: 0.45 + energy * 0.25, blue: 0.82 - energy * 0.35, alpha: 0.18 + energy * 0.36),
                    CGColor(red: 1.0, green: 0.45, blue: 0.82, alpha: 0.0),
                ] as CFArray,
                locations: [0.0, 0.50, 1.0]
            )!
            cg.drawRadialGradient(
                coreGrad,
                startCenter: coreCenter, startRadius: 0,
                endCenter: coreCenter, endRadius: radius * (0.38 + energy * 0.42),
                options: []
            )
            cg.restoreGState()
        }

        // 4. Delicate upper-left crystalline specular sheen (keeps saturation crisp, zero chalky washout)
        let glossCenter = CGPoint(x: center.x - radius * 0.34, y: center.y + radius * 0.42)
        let glossGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.42),
                CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.08),
                CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0),
            ] as CFArray,
            locations: [0.0, 0.42, 1.0]
        )!
        cg.drawRadialGradient(
            glossGrad,
            startCenter: glossCenter, startRadius: 0,
            endCenter: glossCenter, endRadius: radius * 0.58,
            options: []
        )

        // 5. Crisp frosted glass rim ring (just like Apple's Siri / HomePod sphere!)
        let rimRect = orbRect.insetBy(dx: size * 0.022, dy: size * 0.022)
        cg.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.56))
        cg.setLineWidth(max(1.0, size * 0.040))
        cg.strokeEllipse(in: rimRect)

        cg.restoreGState()
    }

    /// Apple HIG macOS 27 monochrome template orb (`isTemplate = true`).
    /// Clean crystalline ring + internal dynamic Siri waveform bars that dance with voice loudness!
    private static func drawMonochromeTemplateOrb(
        in cg: CGContext,
        size: CGFloat,
        phase: CGFloat,
        level: CGFloat,
        isActive: Bool
    ) {
        let clamped = max(0, min(1, level))
        let center = CGPoint(x: size * 0.5, y: size * 0.5)
        let radius = size * 0.415
        let orbRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        cg.saveGState()
        cg.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        cg.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))

        let ringWidth = size * (isActive ? (0.072 + clamped * 0.022) : 0.075)
        cg.setLineWidth(ringWidth)
        cg.strokeEllipse(in: orbRect)

        // 5 balanced vertical Siri waveform capsules inside the ring
        let barCount = 5
        let barWidth = size * 0.068
        let spacing = size * 0.118
        let totalSpan = CGFloat(barCount - 1) * spacing
        let baseProfile: [CGFloat] = [0.22, 0.42, 0.56, 0.42, 0.22]

        for i in 0..<barCount {
            let bx = center.x - totalSpan * 0.5 + CGFloat(i) * spacing
            let waveHeight: CGFloat
            if isActive {
                let osc = 0.5 + 0.5 * sin(phase * 2.4 + CGFloat(i) * 1.15)
                let minH = baseProfile[i] * 0.52
                let maxH = min(0.64, baseProfile[i] + 0.22)
                waveHeight = size * (minH + (maxH - minH) * (0.20 + clamped * 0.80) * (0.45 + 0.55 * osc))
            } else {
                waveHeight = size * baseProfile[i] * 0.72
            }

            let rect = CGRect(
                x: bx - barWidth * 0.5,
                y: center.y - waveHeight * 0.5,
                width: barWidth,
                height: waveHeight
            )
            let path = CGPath(roundedRect: rect, cornerWidth: barWidth * 0.5, cornerHeight: barWidth * 0.5, transform: nil)
            cg.addPath(path)
            cg.fillPath()
        }

        cg.restoreGState()
    }
}
