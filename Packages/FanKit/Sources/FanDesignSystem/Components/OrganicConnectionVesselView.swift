import SwiftUI

/// Smooth C∞ asymmetric river-pebble contour generated from low-order organic harmonics:
///   r(θ) = R₀ · (1 + a₂·cos(2θ − φ₂) + a₃·cos(3θ + φ₃) + a₄·cos(4θ − φ₄))
/// Produces a serene, sculptural stone silhouette that morphs organically like liquid ceramic
/// when its phase angles drift at golden-ratio intervals.
public struct OrganicPebbleShape: Shape {
    public var phase2: Double
    public var phase3: Double
    public var phase4: Double
    public var a2: Double
    public var a3: Double
    public var a4: Double

    public init(
        phase2: Double = 0.4,
        phase3: Double = 1.1,
        phase4: Double = 2.2,
        a2: Double = 0.082,
        a3: Double = 0.052,
        a4: Double = 0.018
    ) {
        self.phase2 = phase2
        self.phase3 = phase3
        self.phase4 = phase4
        self.a2 = a2
        self.a3 = a3
        self.a4 = a4
    }

    public func point(at theta: Double, in rect: CGRect) -> CGPoint {
        let cx = rect.midX
        let cy = rect.midY
        let maxR = min(rect.width, rect.height) / 2.0
        let norm = 1.0 + abs(a2) + abs(a3) + abs(a4)
        let baseR = maxR / norm
        let r = baseR * (
            1.0
            + a2 * cos(2.0 * theta - phase2)
            + a3 * cos(3.0 * theta + phase3)
            + a4 * cos(4.0 * theta - phase4)
        )
        return CGPoint(
            x: cx + CGFloat(r * cos(theta)),
            y: cy + CGFloat(r * sin(theta))
        )
    }

    public func path(in rect: CGRect) -> Path {
        let samples = 180
        var path = Path()
        for i in 0..<samples {
            let theta = (Double(i) / Double(samples)) * .pi * 2.0
            let pt = point(at: theta, in: rect)
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        return path
    }
}

/// Sculptural river-pebble connection & loading vessel with living topographical wireframe contours:
/// - Pure flat ceramic/obsidian organic pebble core with soft ambient shadow (zero gradients, zero dots).
/// - Layered organic wireframes that drift in fluid parallax, breathe harmoniously, and carry a silky
///   trimmed luminous line-flow directly along the wireframe path while connecting or scanning.
/// - Interactive tactile touch: pressing the stone softly compresses the pebble while blooming the
///   surrounding wireframes outward like ripples on still water.
public struct OrganicConnectionVesselView: View {
    public enum Mode: Equatable, Sendable {
        case idle
        case blocked
        case scanning
        case connecting
    }

    let mode: Mode
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var isTouching = false
    @State private var rippleBoost: CGFloat = 0

    public init(mode: Mode, size: CGFloat = 148) {
        self.mode = mode
        self.size = size
    }

    private var isLiveMotion: Bool {
        (mode == .connecting || mode == .scanning) && !reduceMotion
    }

    public var body: some View {
        let stageSize = size + 62
        Group {
            if isLiveMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    pebbleStage(time: t)
                }
            } else {
                pebbleStage(time: 0)
            }
        }
        .frame(width: stageSize, height: stageSize)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isTouching else { return }
                    isTouching = true
                    FanHaptics.impact(.light)
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.68)) {
                        rippleBoost = 1.0
                    }
                }
                .onEnded { _ in
                    isTouching = false
                    withAnimation(.spring(response: 0.58, dampingFraction: 0.62)) {
                        rippleBoost = 0.0
                    }
                }
        )
    }

    private func pebbleStage(time t: Double) -> some View {
        let active = isLiveMotion
        let speed = mode == .connecting ? 1.0 : 0.65

        // Incommensurate golden-ratio phase drift for calm, non-repeating organic liquid-stone motion
        let p2 = 0.45 + (active ? t * 0.72 * speed : 0)
        let p3 = 1.25 + (active ? t * 0.46 * speed : 0)
        let p4 = 2.10 - (active ? t * 0.29 * speed : 0)

        let breath = active ? (1.0 + 0.016 * sin(t * 1.50)) : 1.0
        let touchCoreScale: CGFloat = 1.0 - 0.042 * rippleBoost
        let touchInnerWireScale: CGFloat = 1.0 + 0.048 * rippleBoost
        let touchOuterWireScale: CGFloat = 1.0 + 0.075 * rippleBoost

        // Core solid river pebble
        let corePebble = OrganicPebbleShape(
            phase2: p2,
            phase3: p3,
            phase4: p4,
            a2: active ? (0.084 + 0.014 * sin(t * 1.1)) : 0.080,
            a3: active ? (0.052 + 0.010 * cos(t * 0.85)) : 0.048,
            a4: 0.018
        )

        // Inner topographical wireframe (fluid phase-lag parallax)
        let innerWire = OrganicPebbleShape(
            phase2: p2 - 0.58,
            phase3: p3 + 0.45,
            phase4: p4 - 0.30,
            a2: active ? (0.092 + 0.012 * cos(t * 0.95)) : 0.090,
            a3: 0.056,
            a4: 0.016
        )

        // Outer floating wireframe contour (wider counter-drifting echo)
        let outerWire = OrganicPebbleShape(
            phase2: -p2 * 0.62 + 1.15,
            phase3: p3 * 0.78 + 2.05,
            phase4: p4 + 0.85,
            a2: active ? (0.098 + 0.014 * sin(t * 0.75)) : 0.094,
            a3: 0.054,
            a4: 0.015
        )

        let wireInk = FanColor.inkPrimary
        let breathWave1 = active ? (0.5 + 0.5 * sin(t * 1.50 - 0.4)) : 0.5
        let breathWave2 = active ? (0.5 + 0.5 * sin(t * 1.50 - 1.5)) : 0.5

        let innerAlpha = (colorScheme == .dark ? 0.14 : 0.11)
            + (active ? 0.10 * breathWave1 : 0.03)
            + 0.12 * Double(rippleBoost)
        let outerAlpha = (colorScheme == .dark ? 0.07 : 0.055)
            + (active ? 0.09 * breathWave2 : 0.025)
            + 0.09 * Double(rippleBoost)

        let innerScale = (active ? (1.0 + 0.024 * sin(t * 1.50 - 0.5)) : 1.0) * touchInnerWireScale
        let outerScale = (active ? (1.0 + 0.042 * sin(t * 1.50 - 1.3)) : 1.0) * touchOuterWireScale

        // Continuous line-sweep fraction along the wireframe perimeter (0...1)
        let sweepHead = active ? (t * (mode == .connecting ? 0.34 : 0.22)).truncatingRemainder(dividingBy: 1.0) : 0.0
        let sweepLen = 0.24
        let impellerDeg = active ? t * (mode == .connecting ? 150.0 : 75.0) : 16.0

        return ZStack {
            // 1. Outer breathing counter-drift wireframe contour
            outerWire
                .stroke(wireInk.opacity(outerAlpha), style: StrokeStyle(lineWidth: 0.95, lineCap: .round))
                .frame(width: size + 44, height: size + 44)
                .scaleEffect(outerScale)

            // 2. Inner parallax topographical wireframe contour
            innerWire
                .stroke(wireInk.opacity(innerAlpha), style: StrokeStyle(lineWidth: 1.05, lineCap: .round))
                .frame(width: size + 20, height: size + 20)
                .scaleEffect(innerScale)

            // 3. Silky flowing line-highlight gliding directly along the wireframe (pure line, zero dots)
            if active {
                flowingWireArc(
                    shape: innerWire,
                    head: sweepHead,
                    length: sweepLen,
                    color: wireInk.opacity(colorScheme == .dark ? 0.52 : 0.44),
                    lineWidth: 1.55
                )
                .frame(width: size + 20, height: size + 20)
                .scaleEffect(innerScale)

                flowingWireArc(
                    shape: outerWire,
                    head: (1.0 - sweepHead * 0.72 + 0.35).truncatingRemainder(dividingBy: 1.0),
                    length: 0.18,
                    color: wireInk.opacity(colorScheme == .dark ? 0.26 : 0.22),
                    lineWidth: 1.2
                )
                .frame(width: size + 44, height: size + 44)
                .scaleEffect(outerScale)
            }

            // 4. Sculpted flat ceramic / lifted graphite river-pebble body
            corePebble
                .fill(FanColor.tileActiveSurface)
                .frame(width: size, height: size)
                .scaleEffect(breath * touchCoreScale)
                .shadow(color: FanColor.cardShadow, radius: active ? 22 : 16, y: active ? 10 : 7)

            // 5. Minimalist center hardware emblem
            centerGlyph(impellerAngle: impellerDeg)
                .scaleEffect(touchCoreScale)
        }
    }

    /// Renders a seamless wrap-around trimmed stroke segment directly along a closed organic wireframe.
    @ViewBuilder
    private func flowingWireArc(
        shape: OrganicPebbleShape,
        head: Double,
        length: Double,
        color: Color,
        lineWidth: CGFloat
    ) -> some View {
        let start = head - length
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
        if start >= 0 {
            shape
                .trim(from: start, to: head)
                .stroke(color, style: style)
        } else {
            ZStack {
                shape
                    .trim(from: 1.0 + start, to: 1.0)
                    .stroke(color, style: style)
                shape
                    .trim(from: 0.0, to: head)
                    .stroke(color, style: style)
            }
        }
    }

    @ViewBuilder
    private func centerGlyph(impellerAngle: Double) -> some View {
        let iconSize = size * 0.34
        switch mode {
        case .blocked:
            Image(systemName: "antenna.radiowaves.left.and.right.slash")
                .font(.system(size: size * 0.24, weight: .light))
                .foregroundStyle(FanColor.textSecondary)

        case .idle, .scanning, .connecting:
            Canvas { context, canvasSize in
                let cx = canvasSize.width / 2
                let cy = canvasSize.height / 2
                let bladeR = min(canvasSize.width, canvasSize.height) * 0.38
                let statorR = min(canvasSize.width, canvasSize.height) * 0.47
                let ink = mode == .idle ? FanColor.textPrimary.opacity(0.86) : FanColor.inkPrimary

                // Delicate circular stator hairline framing the impeller
                context.stroke(
                    Path(ellipseIn: CGRect(x: cx - statorR, y: cy - statorR, width: statorR * 2, height: statorR * 2)),
                    with: .color(ink.opacity(mode == .idle ? 0.14 : 0.20)),
                    style: StrokeStyle(lineWidth: 1.0)
                )

                // Sculpted 3-blade aerodynamic fan impeller
                for idx in 0..<3 {
                    var ctx = context
                    ctx.translateBy(x: cx, y: cy)
                    ctx.rotate(by: .degrees(impellerAngle + Double(idx) * 120.0))

                    var blade = Path()
                    blade.move(to: CGPoint(x: 0, y: -bladeR * 0.22))
                    blade.addCurve(
                        to: CGPoint(x: bladeR * 0.24, y: -bladeR),
                        control1: CGPoint(x: -bladeR * 0.42, y: -bladeR * 0.46),
                        control2: CGPoint(x: -bladeR * 0.22, y: -bladeR * 0.98)
                    )
                    blade.addCurve(
                        to: CGPoint(x: bladeR * 0.20, y: -bladeR * 0.16),
                        control1: CGPoint(x: bladeR * 0.54, y: -bladeR * 0.76),
                        control2: CGPoint(x: bladeR * 0.39, y: -bladeR * 0.26)
                    )
                    blade.closeSubpath()

                    ctx.fill(blade, with: .color(ink))
                }

                let hubR = bladeR * 0.22
                context.fill(
                    Path(ellipseIn: CGRect(x: cx - hubR, y: cy - hubR, width: hubR * 2, height: hubR * 2)),
                    with: .color(ink)
                )
            }
            .frame(width: iconSize, height: iconSize)
        }
    }
}
