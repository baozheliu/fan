import SwiftUI

/// Flagship sculptural 360° ceramic wind dial with cinema rack-focus choreography:
/// - At rest: pure, commanding sculpted 5-blade industrial rotor with true brushless-motor RPM physics
///   inside an uncluttered ceramic/obsidian disc, paired with a serene single-line readout below.
/// - While tuning (dragging ring or switching gear): rack-focuses smoothly from the physical rotor
///   (melting softly into frosted depth-of-field while still spinning live) to crystal-clear 62pt numeric telemetry,
///   then gracefully returns focus to the spinning turbine 1.15s after confirmation.
public struct TactileWindDialView: View {
    let speedPercent: Int
    let modeTitle: String
    let subtitle: String
    let isRunning: Bool
    let isNaturalWind: Bool
    let isTurbo: Bool
    let gearDetents: [Int]
    let onDragSpeed: (Int) -> Void
    let onCommitSpeed: (Int) -> Void
    let onTapCenterToggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var rotorPhysics = DialRotorPhysics()
    @State private var isRotorTicking = false
    @State private var isNumericFocusVisible = false
    @State private var numericDismissTask: Task<Void, Never>?
    @State private var dragSpeed: Double?
    @State private var dragStartSpeed: Double?
    @State private var dragStartLocation: CGPoint?
    @State private var dragMode: DragMode?
    @State private var lastHapticBucket: Int = -1
    @State private var knobHintPulse = false

    private enum DragMode {
        case radial
        case vertical
    }

    public init(
        speedPercent: Int,
        modeTitle: String,
        subtitle: String,
        isRunning: Bool,
        isNaturalWind: Bool,
        isTurbo: Bool,
        gearDetents: [Int] = [25, 40, 60, 100],
        onDragSpeed: @escaping (Int) -> Void,
        onCommitSpeed: @escaping (Int) -> Void,
        onTapCenterToggle: @escaping () -> Void
    ) {
        self.speedPercent = speedPercent
        self.modeTitle = modeTitle
        self.subtitle = subtitle
        self.isRunning = isRunning
        self.isNaturalWind = isNaturalWind
        self.isTurbo = isTurbo
        self.gearDetents = gearDetents
        self.onDragSpeed = onDragSpeed
        self.onCommitSpeed = onCommitSpeed
        self.onTapCenterToggle = onTapCenterToggle
    }

    private var displayedSpeed: Int {
        if let dragSpeed {
            return Int(dragSpeed.rounded())
        }
        return speedPercent
    }

    private var progress: Double {
        if isTurbo && dragSpeed == nil { return 1.0 }
        return min(1.0, max(0.0, Double(displayedSpeed) / 100.0))
    }

    private var isDragging: Bool { dragSpeed != nil }

    private var showNumericHUD: Bool {
        isDragging || isNumericFocusVisible
    }

    public var body: some View {
        let outerSize: CGFloat = 224
        let innerDiscSize: CGFloat = 184
        let ringRadius: CGFloat = (outerSize - 16) / 2

        VStack(spacing: 8) {
            ZStack {
                // 0. Subtle Turbo kinetic pulse aura (pure monochrome, zero red)
                if isTurbo && !reduceMotion {
                    TurboPulseAura(diameter: outerSize + 8)
                        .allowsHitTesting(false)
                }

                // 1. Recessed 360° matte track + 4 gear landmark micro-dots + active ink arc
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let trackWidth: CGFloat = isDragging ? 6.8 : 5.0

                    // Outer recessed track
                    let track = Path { p in
                        p.addArc(
                            center: center,
                            radius: ringRadius,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(270),
                            clockwise: false
                        )
                    }
                    context.stroke(
                        track,
                        with: .color(FanColor.elevatedSurface),
                        style: StrokeStyle(lineWidth: trackWidth, lineCap: .round)
                    )

                    // Whisper-subtle gear landmark micro-dots on untouched part of track
                    for detent in gearDetents where detent > 0 && detent < 100 {
                        let frac = Double(detent) / 100.0
                        if frac > progress + 0.02 {
                            let deg = -90.0 + frac * 360.0
                            let rad = deg * .pi / 180.0
                            let pt = CGPoint(x: center.x + cos(rad) * ringRadius, y: center.y + sin(rad) * ringRadius)
                            let r: CGFloat = 1.5
                            context.fill(
                                Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)),
                                with: .color(FanColor.textTertiary.opacity(0.42))
                            )
                        }
                    }

                    // Active monochrome progress arc starting cleanly from 12 o'clock
                    if progress > 0.002 {
                        let endDeg = -90.0 + progress * 360.0
                        let activeArc = Path { p in
                            p.addArc(
                                center: center,
                                radius: ringRadius,
                                startAngle: .degrees(-90),
                                endAngle: .degrees(endDeg),
                                clockwise: false
                            )
                        }
                        context.stroke(
                            activeArc,
                            with: .color(FanColor.inkPrimary),
                            style: StrokeStyle(lineWidth: isTurbo ? 6.2 : trackWidth, lineCap: .round)
                        )

                        // Sculpted leading dot marker
                        if progress < 0.995 || isDragging {
                            let rad = endDeg * .pi / 180.0
                            let tip = CGPoint(x: center.x + cos(rad) * ringRadius, y: center.y + sin(rad) * ringRadius)
                            let r: CGFloat = isDragging ? 8.0 : (knobHintPulse ? 7.0 : 5.6)

                            let halo = CGRect(x: tip.x - r - 4.2, y: tip.y - r - 4.2, width: (r + 4.2) * 2, height: (r + 4.2) * 2)
                            context.fill(Path(ellipseIn: halo), with: .color(FanColor.inkPrimary.opacity(isDragging || knobHintPulse ? 0.14 : 0.07)))

                            let knob = CGRect(x: tip.x - r, y: tip.y - r, width: r * 2, height: r * 2)
                            context.fill(Path(ellipseIn: knob), with: .color(FanColor.tileActiveSurface))
                            context.stroke(Path(ellipseIn: knob), with: .color(FanColor.inkPrimary), lineWidth: 2.2)
                        }
                    }
                }
                .frame(width: outerSize, height: outerSize)

                // 2. Clean sculpted ceramic / lifted graphite inner disc (pure flat tone, zero clutter)
                Circle()
                    .fill(FanColor.tileActiveSurface)
                    .frame(width: innerDiscSize, height: innerDiscSize)
                    .overlay(
                        Circle()
                            .strokeBorder(FanColor.borderSubtle, lineWidth: 0.7)
                    )
                    .shadow(color: FanColor.cardShadow, radius: isDragging ? 24 : 18, y: isDragging ? 10 : 7)

                // 3. Cinema Rack-Focus Interior: Pure Sculpted 5-Blade Rotor <-> Crisp 62pt Speed HUD
                dialInteriorStage(innerDiscSize: innerDiscSize)
            }
            .frame(width: outerSize, height: outerSize)
            .scaleEffect(isDragging ? 1.016 : 1.0)
            .animation(.spring(response: 0.26, dampingFraction: 0.8), value: isDragging)
            .contentShape(Circle())
            .onTapGesture {
                FanHaptics.impact(.medium)
                onTapCenterToggle()
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .local)
                    .onChanged { value in
                        let center = CGPoint(x: outerSize / 2, y: outerSize / 2)
                        if dragStartLocation == nil {
                            numericDismissTask?.cancel()
                            dragStartLocation = value.startLocation
                            dragStartSpeed = Double(speedPercent)
                            let dx = value.startLocation.x - center.x
                            let dy = value.startLocation.y - center.y
                            let dist = hypot(dx, dy)
                            dragMode = dist > 68 ? .radial : .vertical
                            lastHapticBucket = speedPercent / 5
                        }

                        let nextVal: Double
                        switch dragMode ?? .vertical {
                        case .radial:
                            let dx = value.location.x - center.x
                            let dy = value.location.y - center.y
                            var deg = atan2(dy, dx) * 180.0 / .pi + 90.0
                            if deg < 0 { deg += 360.0 }
                            nextVal = min(100, max(0, (deg / 360.0) * 100.0))
                        case .vertical:
                            let base = dragStartSpeed ?? Double(speedPercent)
                            let deltaY = -(value.location.y - (dragStartLocation?.y ?? value.location.y))
                            nextVal = min(100, max(0, base + Double(deltaY / 1.65)))
                        }

                        let rounded = Int(nextVal.rounded())
                        let previous = Int((dragSpeed ?? Double(speedPercent)).rounded())
                        dragSpeed = nextVal

                        if rounded != previous {
                            if gearDetents.contains(rounded) || rounded == 0 || rounded == 100 {
                                FanHaptics.impact(.medium)
                                lastHapticBucket = rounded / 5
                            } else if rounded / 5 != lastHapticBucket {
                                FanHaptics.selection()
                                lastHapticBucket = rounded / 5
                            }
                            onDragSpeed(rounded)
                        }
                    }
                    .onEnded { _ in
                        let finalVal = Int((dragSpeed ?? Double(speedPercent)).rounded())
                        dragSpeed = nil
                        dragStartSpeed = nil
                        dragStartLocation = nil
                        dragMode = nil
                        FanHaptics.selection()
                        onCommitSpeed(finalVal)
                        flashNumericHUD(duration: 1.05)
                    }
            )

            // 4. Serene single-line caption below the dial (never duplicates the HUD label)
            dialBottomStatusLine
                .frame(height: 18)
        }
        .onAppear {
            if displayedSpeed > 0 && !reduceMotion {
                rotorPhysics.prime(for: displayedSpeed, isTurbo: isTurbo)
                isRotorTicking = true
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--demo-dial-hud") {
                isNumericFocusVisible = true
            }
            #endif
            guard !reduceMotion, isRunning else { return }
            withAnimation(.easeInOut(duration: 0.55).delay(0.35)) {
                knobHintPulse = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(950))
                withAnimation(.easeOut(duration: 0.45)) {
                    knobHintPulse = false
                }
            }
        }
        .onChange(of: speedPercent) { oldSpeed, newSpeed in
            if newSpeed > 0 && !reduceMotion {
                isRotorTicking = true
            }
            // Brief focus pull when user taps a discrete gear pill (not during Natural Wind continuous updates)
            if !isDragging && !isNaturalWind && oldSpeed != newSpeed {
                flashNumericHUD(duration: 1.1)
            }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced {
                isRotorTicking = false
            } else if displayedSpeed > 0 {
                isRotorTicking = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("风速调节盘")
        .accessibilityValue("\(modeTitle)，当前风速 \(displayedSpeed)%，轻点开关，滑动调节")
        .accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onCommitSpeed(min(100, speedPercent + 5))
            case .decrement:
                onCommitSpeed(max(0, speedPercent - 5))
            @unknown default:
                break
            }
        }
    }

    private func flashNumericHUD(duration: Double) {
        numericDismissTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
            isNumericFocusVisible = true
        }
        numericDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(duration * 1000)))
            guard !Task.isCancelled, !isDragging else { return }
            withAnimation(.spring(response: 0.48, dampingFraction: 0.86)) {
                isNumericFocusVisible = false
            }
        }
    }

    @ViewBuilder
    private var dialBottomStatusLine: some View {
        if isDragging {
            Text(subtitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(FanColor.textSecondary)
                .transition(.opacity)
        } else if showNumericHUD {
            Color.clear
        } else if !isRunning {
            Button {
                FanHaptics.impact(.medium)
                onTapCenterToggle()
            } label: {
                HStack(spacing: 5) {
                    Text("已暂停")
                        .foregroundStyle(FanColor.textSecondary)
                    Text("·")
                        .foregroundStyle(FanColor.textTertiary)
                    Text("轻点开启")
                        .foregroundStyle(FanColor.textPrimary)
                }
                .font(.caption.weight(.medium))
            }
            .buttonStyle(.plain)
            .transition(.opacity)
        } else {
            HStack(spacing: 6) {
                if isTurbo {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FanColor.textPrimary)
                }
                Text(modeTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(FanColor.textSecondary)

                Text("·")
                    .font(.caption)
                    .foregroundStyle(FanColor.textTertiary)
                Text("\(displayedSpeed)%")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(FanColor.textPrimary)
                    .contentTransition(.numericText(value: Double(displayedSpeed)))

                if isNaturalWind {
                    LiveBreezeMicroWave(color: FanColor.inkPrimary, reduceMotion: reduceMotion)
                        .frame(width: 28, height: 10)
                        .padding(.leading, 2)
                }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private func dialInteriorStage(innerDiscSize: CGFloat) -> some View {
        let shouldTick = (isRotorTicking || displayedSpeed > 0) && !reduceMotion
        if shouldTick {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let state = rotorPhysics.step(
                    at: timeline.date,
                    targetPercent: displayedSpeed,
                    isTurbo: isTurbo
                )
                let _ = stopTickingIfCoastedToRest(state: state)
                dialInteriorContent(
                    innerDiscSize: innerDiscSize,
                    angleDeg: state.angleDeg,
                    omegaDegPerSec: state.omegaDegPerSec
                )
            }
        } else {
            dialInteriorContent(
                innerDiscSize: innerDiscSize,
                angleDeg: rotorPhysics.angleDeg,
                omegaDegPerSec: 0
            )
        }
    }

    private func stopTickingIfCoastedToRest(state: DialRotorPhysics.FrameState) -> Bool {
        if displayedSpeed == 0 && state.omegaDegPerSec < 0.8 && isRotorTicking {
            Task { @MainActor in
                isRotorTicking = false
            }
        }
        return true
    }

    private func dialInteriorContent(
        innerDiscSize: CGFloat,
        angleDeg: Double,
        omegaDegPerSec: Double
    ) -> some View {
        let normalizedSpin = min(1.0, omegaDegPerSec / 510.0)
        let rotorDiameter = innerDiscSize - 24
        let isFocusedOnNumbers = showNumericHUD

        return ZStack {
            // Layer 1: Commanding Sculpted 5-Blade Industrial Rotor
            // Full architectural clarity at rest; gracefully recedes into frosted depth-of-field when pulling numeric focus.
            SculptedDialRotorCanvas(
                angleDeg: angleDeg,
                normalizedSpin: normalizedSpin,
                isRunning: isRunning || omegaDegPerSec > 1.0,
                isDark: colorScheme == .dark
            )
            .frame(width: rotorDiameter, height: rotorDiameter)
            .scaleEffect(isFocusedOnNumbers ? 1.12 : (isRunning ? 1.0 : 0.96))
            .opacity(isFocusedOnNumbers ? 0.11 : (isRunning ? 1.0 : 0.42))
            .blur(radius: isFocusedOnNumbers ? 3.5 : 0)
            .allowsHitTesting(false)

            // Layer 2: Precision Numeric Telemetry HUD (only crystallizes while tuning or right after speed change)
            VStack(spacing: 4) {
                Text(modeTitle)
                    .font(.caption.weight(.medium))
                    .tracking(1.0)
                    .foregroundStyle(FanColor.textSecondary)

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(displayedSpeed)")
                        .font(.system(size: 62, weight: .ultraLight, design: .rounded).monospacedDigit())
                        .foregroundStyle(displayedSpeed > 0 ? FanColor.textPrimary : FanColor.textTertiary)
                        .contentTransition(.numericText(value: Double(displayedSpeed)))
                    Text("%")
                        .font(.system(size: 18, weight: .light, design: .rounded))
                        .foregroundStyle(FanColor.textSecondary)
                }
            }
            .scaleEffect(isFocusedOnNumbers ? 1.0 : 0.86)
            .opacity(isFocusedOnNumbers ? 1.0 : 0.0)
            .allowsHitTesting(false)
        }
        .animation(.spring(response: 0.40, dampingFraction: 0.84), value: isFocusedOnNumbers)
        .animation(.easeOut(duration: 0.30), value: isRunning)
    }
}

/// Frame-delta angular momentum integrator for jump-free brushless motor spool-up and coast-down inertia.
@MainActor
private final class DialRotorPhysics {
    struct FrameState {
        let angleDeg: Double
        let omegaDegPerSec: Double
    }

    private(set) var angleDeg: Double = 18.0
    private(set) var omegaDegPerSec: Double = 0.0
    private var lastTimestamp: TimeInterval?

    func prime(for percent: Int, isTurbo: Bool) {
        omegaDegPerSec = Self.targetOmega(for: percent, isTurbo: isTurbo)
        lastTimestamp = Date().timeIntervalSinceReferenceDate
    }

    func step(at date: Date, targetPercent: Int, isTurbo: Bool) -> FrameState {
        let now = date.timeIntervalSinceReferenceDate
        let dt: Double
        if let prev = lastTimestamp {
            dt = min(0.05, max(0.0, now - prev))
        } else {
            dt = 0.016
        }
        lastTimestamp = now

        let target = Self.targetOmega(for: targetPercent, isTurbo: isTurbo)
        // Crisp brushless torque on spool-up; authentic aerodynamic free-wheel inertia on coast-down
        let tau = target >= omegaDegPerSec ? 0.26 : 0.65
        let alpha = 1.0 - exp(-dt / tau)
        omegaDegPerSec += (target - omegaDegPerSec) * alpha
        if target == 0 && omegaDegPerSec < 0.6 {
            omegaDegPerSec = 0
        }

        angleDeg = (angleDeg + omegaDegPerSec * dt).truncatingRemainder(dividingBy: 360.0)
        return FrameState(angleDeg: angleDeg, omegaDegPerSec: omegaDegPerSec)
    }

    /// Optically calibrated RPM curve (keeps 60fps completely free of wagon-wheel aliasing across 1%–100%).
    private static func targetOmega(for percent: Int, isTurbo: Bool) -> Double {
        if isTurbo { return 545.0 }
        let clamped = min(100, max(0, percent))
        if clamped == 0 { return 0.0 }
        let norm = Double(clamped) / 100.0
        // Smooth physical power curve: 1% -> ~34°/s (meditative), 25% -> ~116°/s, 60% -> ~280°/s, 100% -> 505°/s
        return 30.0 + 475.0 * pow(norm, 1.22)
    }
}

/// Master-craft 5-blade wide transparent crystal / frosted-acrylic fan rotor (MUJI / Balmuda / iOS 26 Liquid Glass):
/// - Five generously wide, forward-swept sculptural airfoil blades that gently overlap near the root,
///   creating natural smoked-glass optical compounding where translucent blades cross.
/// - Zero heavy dark CAD outlines: blades are defined by translucent smoked-glass body density,
///   luminous specular bevel catch-lights along the leading curve, and subtle inner surface facets.
/// - At higher RPMs, staggered translucent blade wakes blend into a silky spun-glass vortex.
private struct SculptedDialRotorCanvas: View {
    let angleDeg: Double
    let normalizedSpin: Double
    let isRunning: Bool
    let isDark: Bool

    private let bladeCount = 5

    var body: some View {
        Canvas { context, size in
            let cx = size.width / 2
            let cy = size.height / 2
            let maxR = min(size.width, size.height) / 2
            let shroudR = maxR - 2.0
            let bladeOuterR = shroudR - 4.0
            let hubOuterR: CGFloat = 20.5
            let hubInnerR: CGFloat = 7.2
            let ink = FanColor.inkPrimary

            // 1. Whisper-quiet precision glass intake housing ring (no cluttered CAD ticks)
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - shroudR, y: cy - shroudR, width: shroudR * 2, height: shroudR * 2)),
                with: .color(ink.opacity(isDark ? 0.11 : 0.075)),
                style: StrokeStyle(lineWidth: 0.75)
            )

            // 2. High-RPM spun-glass motion wake (clean single trailing echo + slipstream tip arcs above ~38%)
            let blurIntensity = max(0.0, (normalizedSpin - 0.36) / 0.64)
            if blurIntensity > 0.01 {
                for idx in 0..<bladeCount {
                    let baseDeg = angleDeg + Double(idx) * (360.0 / Double(bladeCount))

                    // Single clean translucent trailing blade echo
                    var ctx = context
                    ctx.translateBy(x: cx, y: cy)
                    ctx.rotate(by: .degrees(baseDeg - 13.0))
                    let wakeBody = wideTransparentBladePath(r0: hubOuterR * 0.78, r1: bladeOuterR)
                    ctx.fill(wakeBody, with: .color(ink.opacity((isDark ? 0.055 : 0.040) * blurIntensity)))

                    // Delicate high-speed rim airflow arc tracing the blade tip
                    let tipDeg = baseDeg - 52.0
                    let span = 14.0 + 18.0 * blurIntensity
                    var arc = Path()
                    arc.addArc(
                        center: CGPoint(x: cx, y: cy),
                        radius: bladeOuterR + 1.8,
                        startAngle: .degrees(tipDeg - span),
                        endAngle: .degrees(tipDeg),
                        clockwise: false
                    )
                    context.stroke(
                        arc,
                        with: .color(Color.white.opacity((isDark ? 0.16 : 0.55) * blurIntensity)),
                        style: StrokeStyle(lineWidth: 1.0, lineCap: .round)
                    )
                }
            }

            // 3. Five wide, overlapping translucent crystal / smoked-acrylic blades
            //    Drawn in clean optical layers so adjacent blade overlap naturally compounds depth like real glass.
            let bodyAlpha = isDark ? 0.155 : 0.105
            let facetAlpha = isDark ? 0.065 : 0.34
            let rimDarkAlpha = isDark ? 0.24 : 0.17
            let rimSpecularAlpha = isDark ? 0.28 : 0.82

            for idx in 0..<bladeCount {
                let deg = angleDeg + Double(idx) * (360.0 / Double(bladeCount))
                var ctx = context
                ctx.translateBy(x: cx, y: cy)
                ctx.rotate(by: .degrees(deg))

                let r0 = hubOuterR * 0.74
                let r1 = bladeOuterR

                let body = wideTransparentBladePath(r0: r0, r1: r1)
                let facet = bladeInnerSpecularFacetPath(r0: r0, r1: r1)
                let leadingSpec = bladeLeadingSpecularEdgePath(r0: r0, r1: r1)

                // A. Translucent smoked-glass body (overlapping roots naturally double-compound in opacity)
                ctx.fill(body, with: .color(ink.opacity(bodyAlpha)))

                // B. Sculpted 3D molded glass surface reflection facet (subtle curved light plane)
                ctx.fill(facet, with: .color(Color.white.opacity(facetAlpha)))

                // C. Delicate translucent perimeter refractive edge (never a heavy dark cartoon outline)
                ctx.stroke(
                    body,
                    with: .color(ink.opacity(rimDarkAlpha)),
                    style: StrokeStyle(lineWidth: 0.85, lineJoin: .round)
                )

                // D. Luminous polished-acrylic specular catch-light along the swept leading edge
                ctx.stroke(
                    leadingSpec,
                    with: .color(Color.white.opacity(rimSpecularAlpha)),
                    style: StrokeStyle(lineWidth: 1.15, lineCap: .round)
                )
            }

            // 4. Sculpted translucent ceramic-glass center rotor hub cap
            let hubRect = CGRect(x: cx - hubOuterR, y: cy - hubOuterR, width: hubOuterR * 2, height: hubOuterR * 2)
            // Base ceramic cap masking blade roots cleanly
            context.fill(Path(ellipseIn: hubRect), with: .color(FanColor.tileActiveSurface))
            // Soft frosted-glass cap tint
            context.fill(Path(ellipseIn: hubRect), with: .color(ink.opacity(isDark ? 0.14 : 0.065)))
            // Outer refractive hub chamfer
            context.stroke(
                Path(ellipseIn: hubRect),
                with: .color(ink.opacity(isDark ? 0.28 : 0.18)),
                style: StrokeStyle(lineWidth: 0.9)
            )
            // Inner luminous glass bevel highlight
            let bevelRect = hubRect.insetBy(dx: 1.3, dy: 1.3)
            context.stroke(
                Path(ellipseIn: bevelRect),
                with: .color(Color.white.opacity(isDark ? 0.18 : 0.72)),
                style: StrokeStyle(lineWidth: 0.85)
            )

            // Precision minimal center spindle emblem
            let axleRect = CGRect(x: cx - hubInnerR, y: cy - hubInnerR, width: hubInnerR * 2, height: hubInnerR * 2)
            context.fill(Path(ellipseIn: axleRect), with: .color(ink.opacity(isRunning ? (isDark ? 0.45 : 0.28) : 0.14)))
            context.stroke(
                Path(ellipseIn: axleRect),
                with: .color(Color.white.opacity(isDark ? 0.16 : 0.65)),
                style: StrokeStyle(lineWidth: 0.7)
            )
        }
    }

    /// Generously wide (~64° chord) forward-swept sculptural blade inspired by MUJI & Balmuda clear fans.
    /// Broad outer arc sweeps gracefully into a curved root that subtly overlaps the adjacent blade.
    private func wideTransparentBladePath(r0: CGFloat, r1: CGFloat) -> Path {
        var p = Path()
        // Root leading attachment (shifted slightly counter-clockwise for subtle root overlap)
        p.move(to: CGPoint(x: -r0 * 0.62, y: -r0 * 0.78))
        // Broad, confident swept leading edge flaring outward toward the rim
        p.addCurve(
            to: CGPoint(x: r1 * 0.26, y: -r1 * 0.95),
            control1: CGPoint(x: -r1 * 0.44, y: -r1 * 0.54),
            control2: CGPoint(x: -r1 * 0.16, y: -r1 * 0.98)
        )
        // Wide, plush rounded aerodynamic outer tip chord sweeping clockwise along the shroud
        p.addCurve(
            to: CGPoint(x: r1 * 0.82, y: -r1 * 0.50),
            control1: CGPoint(x: r1 * 0.54, y: -r1 * 0.93),
            control2: CGPoint(x: r1 * 0.78, y: -r1 * 0.76)
        )
        // Smooth S-curved trailing edge returning gracefully to the hub cap
        p.addCurve(
            to: CGPoint(x: r0 * 0.76, y: -r0 * 0.64),
            control1: CGPoint(x: r1 * 0.68, y: -r1 * 0.24),
            control2: CGPoint(x: r1 * 0.34, y: -r1 * 0.16)
        )
        p.closeSubpath()
        return p
    }

    /// Soft curved specular light-plane nested inside the upper half of each translucent blade
    /// to convey 3D molded acrylic curvature without using harsh gradients.
    private func bladeInnerSpecularFacetPath(r0: CGFloat, r1: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: -r0 * 0.42, y: -r0 * 0.92))
        p.addCurve(
            to: CGPoint(x: r1 * 0.24, y: -r1 * 0.91),
            control1: CGPoint(x: -r1 * 0.34, y: -r1 * 0.56),
            control2: CGPoint(x: -r1 * 0.10, y: -r1 * 0.94)
        )
        p.addCurve(
            to: CGPoint(x: r1 * 0.60, y: -r1 * 0.64),
            control1: CGPoint(x: r1 * 0.42, y: -r1 * 0.89),
            control2: CGPoint(x: r1 * 0.56, y: -r1 * 0.78)
        )
        p.addCurve(
            to: CGPoint(x: -r0 * 0.42, y: -r0 * 0.92),
            control1: CGPoint(x: r1 * 0.24, y: -r1 * 0.58),
            control2: CGPoint(x: -r1 * 0.08, y: -r1 * 0.42)
        )
        p.closeSubpath()
        return p
    }

    /// Crisp polished-edge specular catch-light tracing the curved leading bevel of the transparent blade.
    private func bladeLeadingSpecularEdgePath(r0: CGFloat, r1: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: -r0 * 0.54, y: -r0 * 0.84))
        p.addCurve(
            to: CGPoint(x: r1 * 0.26, y: -r1 * 0.935),
            control1: CGPoint(x: -r1 * 0.40, y: -r1 * 0.54),
            control2: CGPoint(x: -r1 * 0.14, y: -r1 * 0.96)
        )
        p.addCurve(
            to: CGPoint(x: r1 * 0.68, y: -r1 * 0.66),
            control1: CGPoint(x: r1 * 0.46, y: -r1 * 0.92),
            control2: CGPoint(x: r1 * 0.62, y: -r1 * 0.80)
        )
        return p
    }
}

/// Monochrome breathing outer aura used strictly during Turbo mode to convey high kinetic output without red.
private struct TurboPulseAura: View {
    let diameter: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            Circle()
                .stroke(FanColor.inkPrimary.opacity((1.0 - phase) * 0.16), lineWidth: 1.2)
                .frame(width: diameter, height: diameter)
                .scaleEffect(0.98 + phase * 0.10)
        }
    }
}

/// Delicate monochrome sine wave displayed inside the dial when Natural Wind is active.
private struct LiveBreezeMicroWave: View {
    let color: Color
    let reduceMotion: Bool

    var body: some View {
        if reduceMotion {
            waveCanvas(phase: 0)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                waveCanvas(phase: timeline.date.timeIntervalSinceReferenceDate * 2.5)
            }
        }
    }

    private func waveCanvas(phase: Double) -> some View {
        Canvas { context, size in
            var path = Path()
            let midY = size.height / 2
            let amp = size.height * 0.34
            let steps = 28
            for i in 0...steps {
                let frac = Double(i) / Double(steps)
                let x = frac * size.width
                let env = sin(frac * .pi)
                let y = midY + sin(frac * .pi * 3.0 - phase) * amp * env
                if i == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(path, with: .color(color.opacity(0.55)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
    }
}

/// Compact ring gauge retained for secondary readouts.
public struct GearRingView: View {
    let title: String
    let subtitle: String
    let progress: Double
    let accentColor: Color

    public init(
        title: String,
        subtitle: String,
        progress: Double,
        accentColor: Color = FanColor.inkPrimary
    ) {
        self.title = title
        self.subtitle = subtitle
        self.progress = min(1, max(0, progress))
        self.accentColor = accentColor
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(FanColor.elevatedSurface, lineWidth: 5)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    accentColor,
                    style: StrokeStyle(lineWidth: 5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: progress)

            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(FanColor.textPrimary)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(FanColor.textSecondary)
            }
            .padding(.horizontal, 8)
        }
        .frame(width: 88, height: 88)
    }
}
