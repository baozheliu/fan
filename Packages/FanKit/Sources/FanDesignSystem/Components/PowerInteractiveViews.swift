import SwiftUI

// MARK: - 1. Clean Matte Energy Chamber Bar (Flat Solid Mineral Sage Charging / Solid Graphite Discharging)

public struct EnergyChamberBarView: View {
    let percent: Double
    let isCharging: Bool
    let isActiveLoad: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(percent: Double, isCharging: Bool, isActiveLoad: Bool) {
        self.percent = min(100, max(0, percent))
        self.isCharging = isCharging
        self.isActiveLoad = isActiveLoad
    }

    public var body: some View {
        let fillColor = isCharging ? FanColor.chargingSage : FanColor.barDischargingFill

        GeometryReader { geo in
            let fillW = max(18, geo.size.width * (percent / 100.0))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(FanColor.elevatedSurface)

                Capsule()
                    .fill(fillColor)
                    .frame(width: fillW)
                    .animation(.spring(response: 0.45, dampingFraction: 0.85), value: percent)

                // Subtle quarter proportion benchmarks
                HStack(spacing: 0) {
                    ForEach(1..<4, id: \.self) { _ in
                        Spacer()
                        Rectangle()
                            .fill(FanColor.cardSurface.opacity(0.55))
                            .frame(width: 1, height: 20)
                    }
                    Spacer()
                }
            }
        }
        .frame(height: 20)
    }
}

// MARK: - 2. Interactive 3-Node Hardware Power-Flow Schematic with Animated Icons

public enum PowerTopologyNode: Int, CaseIterable, Identifiable, Sendable {
    case port = 0
    case battery = 1
    case motor = 2

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .port: "接口"
        case .battery: "电芯"
        case .motor: "电机"
        }
    }
}

/// Unified recessed hardware power-flow dock (`接口 ── 电芯 ── 电机`):
/// - Single continuous instrument bay with a sliding ceramic/graphite selector plate (no nested boxes or clashing black circles).
/// - Supports both tap and horizontal finger scrubbing across all 3 hardware nodes with haptic detents.
/// - Bespoke 28pt animated vector hardware glyphs: live USB-C current bars, living battery cell fill, and spinning stator impeller.
public struct PowerFlowTopologyView: View {
    @Binding var selectedNode: PowerTopologyNode
    let portSubtitle: String
    let batterySubtitle: String
    let motorSubtitle: String
    let batteryPercent: Double
    let fanSpeedPercent: Int
    let isChargingFlow: Bool
    let isMotorFlow: Bool

    @Namespace private var nodeNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isScrubbing = false

    public init(
        selectedNode: Binding<PowerTopologyNode>,
        portSubtitle: String,
        batterySubtitle: String,
        motorSubtitle: String,
        batteryPercent: Double = 50,
        fanSpeedPercent: Int = 0,
        isChargingFlow: Bool,
        isMotorFlow: Bool
    ) {
        self._selectedNode = selectedNode
        self.portSubtitle = portSubtitle
        self.batterySubtitle = batterySubtitle
        self.motorSubtitle = motorSubtitle
        self.batteryPercent = batteryPercent
        self.fanSpeedPercent = fanSpeedPercent
        self.isChargingFlow = isChargingFlow
        self.isMotorFlow = isMotorFlow
    }

    public var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                nodeButton(.port, subtitle: portSubtitle)
                flowConduit(isActive: isChargingFlow)
                nodeButton(.battery, subtitle: batterySubtitle)
                flowConduit(isActive: isMotorFlow)
                nodeButton(.motor, subtitle: motorSubtitle)
            }
            .padding(5)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(FanColor.recessedWellSurface)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        isScrubbing = true
                        let width = max(1, geo.size.width)
                        let ratio = min(max(value.location.x / width, 0), 0.999)
                        let idx = Int(ratio * 3.0)
                        if let target = PowerTopologyNode(rawValue: idx), target != selectedNode {
                            FanHaptics.selection()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                selectedNode = target
                            }
                        }
                    }
                    .onEnded { _ in
                        isScrubbing = false
                    }
            )
        }
        .frame(height: 98)
        .animation(.spring(response: 0.30, dampingFraction: 0.82), value: selectedNode)
    }

    private func nodeButton(_ node: PowerTopologyNode, subtitle: String) -> some View {
        let isSelected = selectedNode == node
        let iconColor = isSelected ? FanColor.textPrimary : FanColor.textSecondary.opacity(0.72)

        return Button {
            guard selectedNode != node else { return }
            FanHaptics.selection()
            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                selectedNode = node
            }
        } label: {
            VStack(spacing: 6) {
                nodeIconView(node: node, color: iconColor, isSelected: isSelected)
                    .frame(width: 28, height: 28)
                    .scaleEffect(isSelected ? 1.06 : 0.96)

                VStack(spacing: 1.5) {
                    Text(node.title)
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? FanColor.textPrimary : FanColor.textSecondary)
                    Text(subtitle)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(isSelected ? FanColor.textPrimary.opacity(0.78) : FanColor.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(FanColor.tileActiveSurface)
                        .shadow(color: FanColor.cardShadow, radius: 10, y: 4)
                        .matchedGeometryEffect(id: "powerNodePlate", in: nodeNamespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(node.title)，\(subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func nodeIconView(node: PowerTopologyNode, color: Color, isSelected: Bool) -> some View {
        switch node {
        case .port:
            AnimatedPortNodeGlyph(color: color, isActive: isChargingFlow, reduceMotion: reduceMotion)
        case .battery:
            AnimatedBatteryNodeGlyph(
                color: color,
                percent: batteryPercent,
                isCharging: isChargingFlow,
                isActiveLoad: isMotorFlow,
                reduceMotion: reduceMotion
            )
        case .motor:
            AnimatedMotorImpellerGlyph(
                color: color,
                speedPercent: isMotorFlow ? max(15, fanSpeedPercent) : 0,
                isSelected: isSelected,
                reduceMotion: reduceMotion
            )
        }
    }

    private func flowConduit(isActive: Bool) -> some View {
        Group {
            if isActive && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5
                    conduitCanvas(isActive: true, phase: phase)
                }
            } else {
                conduitCanvas(isActive: isActive, phase: 0.5)
            }
        }
        .frame(width: 24, height: 28)
    }

    private func conduitCanvas(isActive: Bool, phase: Double) -> some View {
        Canvas { context, size in
            let midY = size.height / 2
            var rail = Path()
            rail.move(to: CGPoint(x: 2, y: midY))
            rail.addLine(to: CGPoint(x: size.width - 2, y: midY))
            context.stroke(
                rail,
                with: .color(isActive ? FanColor.inkPrimary.opacity(0.18) : FanColor.textTertiary.opacity(0.22)),
                style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: isActive ? [] : [2, 3])
            )

            if isActive {
                // Two smoothly staggered micro-pulses fading cleanly in/out along the hardware bus
                for offset in [0.0, 0.5] {
                    let p = (phase + offset).truncatingRemainder(dividingBy: 1.0)
                    let envelope = sin(p * .pi)
                    let x = 3 + CGFloat(p) * (size.width - 6)
                    let r: CGFloat = 1.6 + CGFloat(envelope) * 0.9
                    context.fill(
                        Path(ellipseIn: CGRect(x: x - r, y: midY - r, width: r * 2, height: r * 2)),
                        with: .color(FanColor.inkPrimary.opacity(0.25 + 0.65 * envelope))
                    )
                }
            }
        }
    }
}

// MARK: - Bespoke 28pt Animated Precision Hardware Glyphs

private struct AnimatedMotorImpellerGlyph: View {
    let color: Color
    let speedPercent: Int
    let isSelected: Bool
    let reduceMotion: Bool

    var body: some View {
        if speedPercent > 0 && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let rate = 85.0 + Double(speedPercent) * 3.1
                impellerCanvas(angleDeg: t * rate)
            }
        } else {
            impellerCanvas(angleDeg: 18)
        }
    }

    private func impellerCanvas(angleDeg: Double) -> some View {
        Canvas { context, size in
            let cx = size.width / 2
            let cy = size.height / 2
            let statorR: CGFloat = 11.4
            let bladeR: CGFloat = 8.4

            // Whisper-thin machined stator ring framing the spinning impeller
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - statorR, y: cy - statorR, width: statorR * 2, height: statorR * 2)),
                with: .color(color.opacity(isSelected ? 0.24 : 0.16)),
                style: StrokeStyle(lineWidth: 1.0)
            )

            for idx in 0..<3 {
                var ctx = context
                ctx.translateBy(x: cx, y: cy)
                ctx.rotate(by: .degrees(angleDeg + Double(idx) * 120.0))

                var blade = Path()
                blade.move(to: CGPoint(x: 0, y: -1.8))
                blade.addCurve(
                    to: CGPoint(x: 2.0, y: -bladeR),
                    control1: CGPoint(x: -3.5, y: -bladeR * 0.46),
                    control2: CGPoint(x: -1.9, y: -bladeR * 0.98)
                )
                blade.addCurve(
                    to: CGPoint(x: 1.7, y: -1.3),
                    control1: CGPoint(x: 4.5, y: -bladeR * 0.76),
                    control2: CGPoint(x: 3.3, y: -bladeR * 0.26)
                )
                blade.closeSubpath()

                ctx.fill(blade, with: .color(color))
            }

            let hubR: CGFloat = 2.1
            context.fill(
                Path(ellipseIn: CGRect(x: cx - hubR, y: cy - hubR, width: hubR * 2, height: hubR * 2)),
                with: .color(color)
            )
        }
        .frame(width: 28, height: 28)
    }
}

private struct AnimatedBatteryNodeGlyph: View {
    let color: Color
    let percent: Double
    let isCharging: Bool
    let isActiveLoad: Bool
    let reduceMotion: Bool

    var body: some View {
        let shouldAnimate = (isCharging || isActiveLoad) && !reduceMotion
        if shouldAnimate {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let period = isCharging ? 1.8 : 2.6
                let phase = t.truncatingRemainder(dividingBy: period) / period
                cellCanvas(phase: phase)
            }
        } else {
            cellCanvas(phase: 0)
        }
    }

    private func cellCanvas(phase: Double) -> some View {
        Canvas { context, size in
            let bodyW: CGFloat = 20.0
            let bodyH: CGFloat = 12.6
            let bx = (size.width - bodyW - 2.6) / 2
            let by = (size.height - bodyH) / 2
            let bodyRect = CGRect(x: bx, y: by, width: bodyW, height: bodyH)

            // Outer machined battery shell
            context.stroke(
                Path(roundedRect: bodyRect, cornerRadius: 3.4),
                with: .color(color),
                style: StrokeStyle(lineWidth: 1.4)
            )
            // Positive terminal cap
            context.fill(
                Path(roundedRect: CGRect(x: bodyRect.maxX + 1.4, y: size.height / 2 - 2.2, width: 1.6, height: 4.4), cornerRadius: 0.8),
                with: .color(color)
            )

            // Live proportional energy core
            let inset: CGFloat = 2.4
            let innerMaxW = bodyW - inset * 2
            let innerH = bodyH - inset * 2
            let baseFrac = min(1.0, max(0.14, percent / 100.0))
            let animatedFrac: Double = {
                if isCharging {
                    // Gentle rhythmic charge-in sweep from current SOC toward top
                    let headroom = max(0.08, 1.0 - baseFrac)
                    return min(1.0, baseFrac + headroom * 0.35 * sin(phase * .pi))
                }
                if isActiveLoad {
                    let breath = 0.04 * sin(phase * .pi * 2)
                    return max(0.12, min(1.0, baseFrac - breath))
                }
                return baseFrac
            }()

            let fillRect = CGRect(
                x: bodyRect.minX + inset,
                y: bodyRect.minY + inset,
                width: innerMaxW * animatedFrac,
                height: innerH
            )
            context.fill(
                Path(roundedRect: fillRect, cornerRadius: 1.5),
                with: .color(color.opacity(isCharging ? 0.38 : 0.88))
            )

            // Crisp micro-bolt centered cleanly over cell when charging
            if isCharging {
                let cx = bodyRect.midX
                let cy = bodyRect.midY
                var bolt = Path()
                bolt.move(to: CGPoint(x: cx + 0.8, y: cy - 3.6))
                bolt.addLine(to: CGPoint(x: cx - 2.2, y: cy + 0.4))
                bolt.addLine(to: CGPoint(x: cx + 0.1, y: cy + 0.4))
                bolt.addLine(to: CGPoint(x: cx - 0.8, y: cy + 3.6))
                bolt.addLine(to: CGPoint(x: cx + 2.2, y: cy - 0.4))
                bolt.addLine(to: CGPoint(x: cx - 0.1, y: cy - 0.4))
                bolt.closeSubpath()
                context.fill(bolt, with: .color(color))
            }
        }
        .frame(width: 28, height: 28)
    }
}

private struct AnimatedPortNodeGlyph: View {
    let color: Color
    let isActive: Bool
    let reduceMotion: Bool

    var body: some View {
        if isActive && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                portCanvas(phase: phase)
            }
        } else {
            portCanvas(phase: 0)
        }
    }

    private func portCanvas(phase: Double) -> some View {
        Canvas { context, size in
            let cx = size.width / 2
            let cy = size.height / 2

            // Sleek horizontal USB-C port shell (20 x 10.6 pt)
            let shellW: CGFloat = 20.0
            let shellH: CGFloat = 10.6
            let shellRect = CGRect(x: cx - shellW / 2, y: cy - shellH / 2, width: shellW, height: shellH)
            context.stroke(
                Path(roundedRect: shellRect, cornerRadius: shellH / 2),
                with: .color(color),
                style: StrokeStyle(lineWidth: 1.4)
            )

            // Inner USB-C tongue bar
            let tongueW: CGFloat = 11.0
            let tongueH: CGFloat = 2.0
            let tongueRect = CGRect(x: cx - tongueW / 2, y: cy - tongueH / 2, width: tongueW, height: tongueH)
            context.fill(
                Path(roundedRect: tongueRect, cornerRadius: 1.0),
                with: .color(color.opacity(isActive ? 0.92 : 0.45))
            )

            // When actively energized, subtle synchronized 3-dot charge cadence inside the port aperture
            if isActive {
                let positions: [CGFloat] = [-4.2, 0, 4.2]
                for (idx, dx) in positions.enumerated() {
                    let wave = (phase - Double(idx) * 0.22 + 1.0).truncatingRemainder(dividingBy: 1.0)
                    let intensity = max(0.0, sin(wave * .pi))
                    let dotR: CGFloat = 1.15
                    let dotY = cy - 2.6
                    context.fill(
                        Path(ellipseIn: CGRect(x: cx + dx - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(color.opacity(0.2 + 0.8 * intensity))
                    )
                }
            }
        }
        .frame(width: 28, height: 28)
    }
}

// MARK: - 3. Tactile Press-and-Hold Confirmation Pill

public struct HoldToConfirmCapsuleButton: View {
    let title: String
    let holdingTitle: String
    let holdDuration: Double
    let onConfirmed: () -> Void

    @State private var isHolding = false
    @State private var progress: CGFloat = 0
    @State private var holdTask: Task<Void, Never>?

    public init(
        title: String,
        holdingTitle: String = "继续按住…",
        holdDuration: Double = 0.85,
        onConfirmed: @escaping () -> Void
    ) {
        self.title = title
        self.holdingTitle = holdingTitle
        self.holdDuration = holdDuration
        self.onConfirmed = onConfirmed
    }

    public var body: some View {
        ZStack {
            Capsule()
                .fill(FanColor.elevatedSurface)

            GeometryReader { geo in
                Capsule()
                    .fill(FanColor.inkPrimary)
                    .frame(width: geo.size.width * progress)
            }
            .clipShape(Capsule())

            HStack(spacing: 6) {
                Image(systemName: isHolding ? "circle.dotted" : "arrow.counterclockwise")
                    .font(.caption.weight(.semibold))
                Text(isHolding ? holdingTitle : title)
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(progress > 0.52 ? FanColor.onInkPrimary : FanColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .scaleEffect(isHolding ? 0.98 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isHolding)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isHolding else { return }
                    startHold()
                }
                .onEnded { _ in
                    cancelHold()
                }
        )
        .onDisappear {
            cancelHold()
        }
    }

    private func startHold() {
        isHolding = true
        FanHaptics.selection()
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            let steps = 28
            let stepNs = UInt64((holdDuration / Double(steps)) * 1_000_000_000)
            for i in 1...steps {
                if Task.isCancelled { return }
                withAnimation(.linear(duration: holdDuration / Double(steps))) {
                    progress = CGFloat(i) / CGFloat(steps)
                }
                if i == steps / 2 {
                    FanHaptics.impact(.light)
                }
                try? await Task.sleep(nanoseconds: stepNs)
            }
            guard !Task.isCancelled else { return }
            FanHaptics.notify(.success)
            onConfirmed()
            isHolding = false
            withAnimation(.easeOut(duration: 0.25)) {
                progress = 0
            }
        }
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
        isHolding = false
        withAnimation(.easeOut(duration: 0.2)) {
            progress = 0
        }
    }
}
