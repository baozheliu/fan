import SwiftUI

/// Flagship sculptural 360° ceramic wind dial with top-lit material sheen,
/// subtle gear-landmark micro-dots, kinetic breeze rings, and dual-mode tactile control.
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

    private var isDragging: Bool { dragSpeed != nil }

    public var body: some View {
        let outerSize: CGFloat = 250
        let innerDiscSize: CGFloat = 208
        let ringRadius: CGFloat = (outerSize - 16) / 2

        ZStack {
            // 0. Subtle Turbo kinetic pulse aura (pure monochrome, zero red)
            if isTurbo && !reduceMotion {
                TurboPulseAura(diameter: outerSize + 8)
                    .allowsHitTesting(false)
            }

            // 1. Recessed 360° matte track + 4 gear landmark micro-dots + active ink arc
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let trackWidth: CGFloat = isDragging ? 7.0 : 5.2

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
                        let r: CGFloat = 1.6
                        context.fill(
                            Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)),
                            with: .color(FanColor.textTertiary.opacity(0.45))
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
                        style: StrokeStyle(lineWidth: isTurbo ? 6.5 : trackWidth, lineCap: .round)
                    )

                    // Sculpted leading dot marker
                    if progress < 0.995 || isDragging {
                        let rad = endDeg * .pi / 180.0
                        let tip = CGPoint(x: center.x + cos(rad) * ringRadius, y: center.y + sin(rad) * ringRadius)
                        let r: CGFloat = isDragging ? 8.2 : 5.8

                        let halo = CGRect(x: tip.x - r - 4.5, y: tip.y - r - 4.5, width: (r + 4.5) * 2, height: (r + 4.5) * 2)
                        context.fill(Path(ellipseIn: halo), with: .color(FanColor.inkPrimary.opacity(isDragging ? 0.14 : 0.07)))

                        let knob = CGRect(x: tip.x - r, y: tip.y - r, width: r * 2, height: r * 2)
                        context.fill(Path(ellipseIn: knob), with: .color(FanColor.cardSurface))
                        context.stroke(Path(ellipseIn: knob), with: .color(FanColor.inkPrimary), lineWidth: 2.2)
                    }
                }
            }
            .frame(width: outerSize, height: outerSize)

            // 2. Sculpted ceramic / anodized aluminum inner disc with directional top sheen
            Circle()
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color(white: 0.145), Color(white: 0.098)]
                            : [Color.white, Color(red: 0.976, green: 0.976, blue: 0.968)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: innerDiscSize, height: innerDiscSize)
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.14), Color.white.opacity(0.03)]
                                    : [Color.white, Color.black.opacity(0.065)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                )
                .shadow(color: FanColor.cardShadow, radius: isDragging ? 26 : 18, y: isDragging ? 11 : 7)

            // 3. Whisper-quiet monochrome kinetic breeze ripples
            ambientBreezeLayer(diameter: innerDiscSize - 16)

            // 4. Centered optical typography & state cue
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    if isTurbo {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    Text(modeTitle)
                        .font(.caption.weight(.medium))
                        .tracking(1.0)
                }
                .foregroundStyle(isRunning ? FanColor.textPrimary : FanColor.textTertiary)

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(displayedSpeed)")
                        .font(.system(size: 64, weight: .ultraLight, design: .rounded).monospacedDigit())
                        .foregroundStyle(displayedSpeed > 0 ? FanColor.textPrimary : FanColor.textTertiary)
                        .contentTransition(.numericText(value: Double(displayedSpeed)))
                    Text("%")
                        .font(.system(size: 18, weight: .light, design: .rounded))
                        .foregroundStyle(FanColor.textSecondary)
                }
                .scaleEffect(isDragging ? 1.06 : 1.0)
                .padding(.vertical, -2)

                if isNaturalWind && !isDragging {
                    LiveBreezeMicroWave(color: FanColor.inkPrimary, reduceMotion: reduceMotion)
                        .frame(width: 64, height: 14)
                } else if !isRunning && !isDragging {
                    HStack(spacing: 4) {
                        Image(systemName: "power")
                            .font(.system(size: 10, weight: .medium))
                        Text("轻点开启")
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(FanColor.textPrimary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4.5)
                    .background(FanColor.elevatedSurface)
                    .clipShape(Capsule())
                } else {
                    Text(isDragging ? "松手确认" : subtitle)
                        .font(.caption2)
                        .foregroundStyle(FanColor.textTertiary)
                }
            }
            .animation(.spring(response: 0.24, dampingFraction: 0.8), value: isDragging)
            .animation(.easeOut(duration: 0.2), value: isRunning)
            .animation(.snappy(duration: 0.2), value: displayedSpeed)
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
                        dragStartLocation = value.startLocation
                        dragStartSpeed = Double(speedPercent)
                        let dx = value.startLocation.x - center.x
                        let dy = value.startLocation.y - center.y
                        let dist = hypot(dx, dy)
                        dragMode = dist > 72 ? .radial : .vertical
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
                }
        )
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

    @ViewBuilder
    private func ambientBreezeLayer(diameter: CGFloat) -> some View {
        let shouldAnimate = isRunning && displayedSpeed > 0 && !reduceMotion
        if shouldAnimate {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let speedBoost = isTurbo ? 2.2 : (0.25 + (Double(max(10, displayedSpeed)) / 100.0) * 1.25)
                let angle = t * speedBoost * 42.0

                ZStack {
                    Circle()
                        .trim(from: 0.0, to: isTurbo ? 0.32 : 0.18)
                        .stroke(FanColor.inkPrimary.opacity(isTurbo ? 0.14 : 0.085), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                        .frame(width: diameter - 8, height: diameter - 8)
                        .rotationEffect(.degrees(angle))

                    Circle()
                        .trim(from: 0.50, to: isTurbo ? 0.80 : 0.68)
                        .stroke(FanColor.inkPrimary.opacity(isTurbo ? 0.10 : 0.055), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                        .frame(width: diameter - 24, height: diameter - 24)
                        .rotationEffect(.degrees(-angle * 0.72))
                }
            }
            .allowsHitTesting(false)
        }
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
