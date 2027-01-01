import SwiftUI

/// Tactile rotary & slide wind dial inspired by Dieter Rams industrial instruments.
/// - Drag along the outer arc or slide vertically inside the dial to tune wind 0–100% smoothly with micro-haptic detents.
/// - Tap the center to quickly toggle power on / off.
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
    @State private var dragSpeed: Double?
    @State private var dragStartSpeed: Double?
    @State private var dragStartLocation: CGPoint?
    @State private var dragMode: DragMode?
    @State private var lastHapticBucket: Int = -1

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

    private var activeTint: Color {
        if isTurbo { return FanColor.dangerRed }
        if isNaturalWind { return FanColor.curveGreen }
        if displayedSpeed == 0 { return FanColor.textTertiary }
        return FanColor.accent
    }

    private var isDragging: Bool { dragSpeed != nil }

    // 270-degree open arc: starts at 135 deg (bottom-left), sweeps clockwise to 405 deg (bottom-right)
    private let startAngleDeg: Double = 135
    private let sweepAngleDeg: Double = 270

    public var body: some View {
        let size: CGFloat = 258

        ZStack {
            // Subtle ceramic dial base plate
            Circle()
                .fill(FanColor.cardSurface)
                .frame(width: size - 36, height: size - 36)
                .shadow(color: FanColor.cardShadow, radius: 18, y: 8)
                .overlay(
                    Circle()
                        .strokeBorder(FanColor.borderSubtle, lineWidth: 0.75)
                )

            // Ambient kinetic air rings responding to wind speed
            ambientBreezeLayer(diameter: size - 56)

            // Precision 60-tick radial scale + smooth active arc
            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let tickOuterR = (min(canvasSize.width, canvasSize.height) / 2) - 4
                let totalTicks = 54

                for i in 0...totalTicks {
                    let frac = Double(i) / Double(totalTicks)
                    let deg = startAngleDeg + frac * sweepAngleDeg
                    let rad = deg * .pi / 180
                    let isMajor = (i % 9 == 0)
                    let tickLen: CGFloat = isMajor ? 10 : 6
                    let r1 = tickOuterR - tickLen
                    let r2 = tickOuterR

                    let p1 = CGPoint(x: center.x + cos(rad) * r1, y: center.y + sin(rad) * r1)
                    let p2 = CGPoint(x: center.x + cos(rad) * r2, y: center.y + sin(rad) * r2)

                    var path = Path()
                    path.move(to: p1)
                    path.addLine(to: p2)

                    let isLit = frac <= progress && (progress > 0)
                    let strokeColor: Color = isLit
                        ? activeTint.opacity(isMajor ? 0.95 : 0.72)
                        : FanColor.textTertiary.opacity(isMajor ? 0.34 : 0.18)

                    context.stroke(
                        path,
                        with: .color(strokeColor),
                        style: StrokeStyle(lineWidth: isMajor ? 2.0 : 1.3, lineCap: .round)
                    )
                }

                // Smooth inner progress track
                let arcR = tickOuterR - 18
                let trackPath = Path { p in
                    p.addArc(
                        center: center,
                        radius: arcR,
                        startAngle: .degrees(startAngleDeg),
                        endAngle: .degrees(startAngleDeg + sweepAngleDeg),
                        clockwise: false
                    )
                }
                context.stroke(
                    trackPath,
                    with: .color(FanColor.elevatedSurface),
                    style: StrokeStyle(lineWidth: 6, lineCap: .round)
                )

                if progress > 0.002 {
                    let activeEnd = startAngleDeg + progress * sweepAngleDeg
                    let activePath = Path { p in
                        p.addArc(
                            center: center,
                            radius: arcR,
                            startAngle: .degrees(startAngleDeg),
                            endAngle: .degrees(activeEnd),
                            clockwise: false
                        )
                    }
                    context.stroke(
                        activePath,
                        with: .color(activeTint),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round)
                    )

                    // Tactile glowing thumb knob on the arc tip
                    let knobRad = activeEnd * .pi / 180
                    let knobCenter = CGPoint(x: center.x + cos(knobRad) * arcR, y: center.y + sin(knobRad) * arcR)
                    let knobRadius: CGFloat = isDragging ? 9.5 : 7.5

                    let haloRect = CGRect(
                        x: knobCenter.x - knobRadius - 4,
                        y: knobCenter.y - knobRadius - 4,
                        width: (knobRadius + 4) * 2,
                        height: (knobRadius + 4) * 2
                    )
                    context.fill(Path(ellipseIn: haloRect), with: .color(activeTint.opacity(isDragging ? 0.24 : 0.14)))

                    let outerKnob = CGRect(
                        x: knobCenter.x - knobRadius,
                        y: knobCenter.y - knobRadius,
                        width: knobRadius * 2,
                        height: knobRadius * 2
                    )
                    context.fill(Path(ellipseIn: outerKnob), with: .color(FanColor.cardSurface))
                    context.stroke(Path(ellipseIn: outerKnob), with: .color(activeTint), lineWidth: 2.5)
                }
            }
            .frame(width: size, height: size)

            // Center Readout & Power Tap Target
            VStack(spacing: 4) {
                Text(modeTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isRunning ? activeTint : FanColor.textTertiary)
                    .tracking(0.8)

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(displayedSpeed)")
                        .font(.system(size: 56, weight: .light, design: .rounded).monospacedDigit())
                        .foregroundStyle(displayedSpeed > 0 ? FanColor.textPrimary : FanColor.textTertiary)
                        .contentTransition(.numericText())
                    Text("%")
                        .font(.system(size: 20, weight: .medium, design: .rounded))
                        .foregroundStyle(FanColor.textSecondary)
                }

                Text(isDragging ? "松手确认风速" : subtitle)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(FanColor.textSecondary)
                    .padding(.top, 2)
            }
            .animation(.easeOut(duration: 0.15), value: isDragging)

            // Bottom mouth power pill
            VStack {
                Spacer()
                Button {
                    FanHaptics.impact(.medium)
                    onTapCenterToggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "power")
                            .font(.caption.weight(.bold))
                        Text(isRunning ? "暂停" : "开启")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(isRunning ? FanColor.textPrimary : FanColor.onInkPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(isRunning ? FanColor.elevatedSurface : FanColor.inkPrimary)
                    .clipShape(Capsule())
                }
                .buttonStyle(TactileScaleButtonStyle(scale: 0.94))
                .accessibilityLabel(isRunning ? "暂停风扇" : "开启风扇")
            }
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .local)
                .onChanged { value in
                    let center = CGPoint(x: size / 2, y: size / 2)
                    if dragStartLocation == nil {
                        dragStartLocation = value.startLocation
                        dragStartSpeed = Double(speedPercent)
                        let dx = value.startLocation.x - center.x
                        let dy = value.startLocation.y - center.y
                        let dist = hypot(dx, dy)
                        // Outer ring -> direct angular dial scrub; inner core -> effortless vertical air slide
                        dragMode = dist > 72 ? .radial : .vertical
                        lastHapticBucket = speedPercent / 5
                    }

                    let nextVal: Double
                    switch dragMode ?? .vertical {
                    case .radial:
                        let dx = value.location.x - center.x
                        let dy = value.location.y - center.y
                        var deg = atan2(dy, dx) * 180 / .pi
                        if deg < 0 { deg += 360 }
                        // Map [135..360] and [0..45] to [0..270]
                        var rel = deg - startAngleDeg
                        if rel < 0 { rel += 360 }
                        if rel > sweepAngleDeg {
                            // Dead zone in bottom mouth (45..135 deg) -> snap to nearest end
                            rel = rel < (sweepAngleDeg + 45) ? sweepAngleDeg : 0
                        }
                        nextVal = min(100, max(0, (rel / sweepAngleDeg) * 100.0))
                    case .vertical:
                        let base = dragStartSpeed ?? Double(speedPercent)
                        let deltaY = -(value.location.y - (dragStartLocation?.y ?? value.location.y))
                        // 1.7pt per 1% feels crisp and controllable with one thumb
                        nextVal = min(100, max(0, base + Double(deltaY / 1.7)))
                    }

                    let rounded = Int(nextVal.rounded())
                    let previous = Int((dragSpeed ?? Double(speedPercent)).rounded())
                    dragSpeed = nextVal

                    if rounded != previous {
                        if gearDetents.contains(rounded) || rounded == 0 || rounded == 100 {
                            FanHaptics.impact(.light)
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
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("风速调节盘")
        .accessibilityValue("\(modeTitle)，当前风速 \(displayedSpeed)%")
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

    @ViewBuilder
    private func ambientBreezeLayer(diameter: CGFloat) -> some View {
        let shouldAnimate = isRunning && displayedSpeed > 0 && !reduceMotion
        if shouldAnimate {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let rpmFactor = 0.25 + (Double(max(10, displayedSpeed)) / 100.0) * 1.4
                let angle = t * rpmFactor * 48.0

                ZStack {
                    Circle()
                        .trim(from: 0.0, to: 0.22)
                        .stroke(activeTint.opacity(0.16), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .frame(width: diameter - 16, height: diameter - 16)
                        .rotationEffect(.degrees(angle))

                    Circle()
                        .trim(from: 0.48, to: 0.72)
                        .stroke(activeTint.opacity(0.12), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                        .frame(width: diameter - 32, height: diameter - 32)
                        .rotationEffect(.degrees(-angle * 0.75))

                    Circle()
                        .trim(from: 0.15, to: 0.34)
                        .stroke(activeTint.opacity(0.08), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                        .frame(width: diameter - 48, height: diameter - 48)
                        .rotationEffect(.degrees(angle * 0.5))
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// Compact ring gauge kept for compatibility and secondary readouts.
public struct GearRingView: View {
    let title: String
    let subtitle: String
    let progress: Double
    let accentColor: Color

    public init(
        title: String,
        subtitle: String,
        progress: Double,
        accentColor: Color = FanColor.accent
    ) {
        self.title = title
        self.subtitle = subtitle
        self.progress = min(1, max(0, progress))
        self.accentColor = accentColor
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(FanColor.elevatedSurface, lineWidth: 6)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    accentColor,
                    style: StrokeStyle(lineWidth: 6, lineCap: .round)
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
