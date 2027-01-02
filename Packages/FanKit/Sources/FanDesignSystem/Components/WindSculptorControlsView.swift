import FanDomain
import SwiftUI

// MARK: - 1. Axis-Guided 2D Wind Pad (Instantly Self-Explanatory)

/// Intuitive 2D graphical wind pad with clear edge direction cues and subtle directional chevrons
/// around the puck so any first-time user immediately understands up/down = strength, left/right = wave depth.
public struct WindFieldXYPadView: View {
    @Binding var baseIntensity: Double
    @Binding var amplitude: Double
    let onLiveChange: () -> Void
    let onCommit: () -> Void

    @State private var isDragging = false
    @State private var lastHapticCell: (Int, Int) = (-1, -1)

    private let minBase: Double = 10
    private let maxBase: Double = 90
    private let minAmp: Double = 0
    private let maxAmp: Double = 45

    public init(
        baseIntensity: Binding<Double>,
        amplitude: Binding<Double>,
        onLiveChange: @escaping () -> Void,
        onCommit: @escaping () -> Void
    ) {
        self._baseIntensity = baseIntensity
        self._amplitude = amplitude
        self.onLiveChange = onLiveChange
        self.onCommit = onCommit
    }

    private var normX: Double {
        min(1, max(0, (amplitude - minAmp) / (maxAmp - minAmp)))
    }

    private var normY: Double {
        min(1, max(0, (baseIntensity - minBase) / (maxBase - minBase)))
    }

    private var moodSummary: String {
        let strength = baseIntensity < 35 ? "轻柔" : (baseIntensity < 65 ? "适中" : "强劲")
        let wave = amplitude < 12 ? "平稳" : (amplitude < 28 ? "舒缓起伏" : "明显起伏")
        return "\(strength) · \(wave)"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("风力与起伏")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FanColor.textSecondary)
                Spacer()
                Text(moodSummary)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(FanColor.textPrimary)
            }

            GeometryReader { geo in
                let padX: CGFloat = 28
                let padY: CGFloat = 24
                let w = max(1, geo.size.width - padX * 2)
                let h = max(1, geo.size.height - padY * 2)
                let puckX = padX + CGFloat(normX) * w
                let puckY = padY + CGFloat(1.0 - normY) * h

                ZStack {
                    // Fine dot matrix + crosshair guides + acoustic contour rings
                    Canvas { context, size in
                        let cols = 6
                        let rows = 4
                        for r in 0...rows {
                            for c in 0...cols {
                                let gx = padX + (CGFloat(c) / CGFloat(cols)) * w
                                let gy = padY + (CGFloat(r) / CGFloat(rows)) * h
                                let dot = CGRect(x: gx - 1, y: gy - 1, width: 2, height: 2)
                                context.fill(Path(ellipseIn: dot), with: .color(FanColor.textTertiary.opacity(0.24)))
                            }
                        }

                        var hLine = Path()
                        hLine.move(to: CGPoint(x: padX, y: puckY))
                        hLine.addLine(to: CGPoint(x: size.width - padX, y: puckY))
                        context.stroke(hLine, with: .color(FanColor.inkPrimary.opacity(isDragging ? 0.16 : 0.07)), lineWidth: 0.9)

                        var vLine = Path()
                        vLine.move(to: CGPoint(x: puckX, y: padY))
                        vLine.addLine(to: CGPoint(x: puckX, y: size.height - padY))
                        context.stroke(vLine, with: .color(FanColor.inkPrimary.opacity(isDragging ? 0.16 : 0.07)), lineWidth: 0.9)

                        let spread = 18.0 + normX * 24.0
                        for ring in 1...2 {
                            let rad = CGFloat(spread) * CGFloat(ring) * 0.65
                            let rect = CGRect(x: puckX - rad, y: puckY - rad, width: rad * 2, height: rad * 2)
                            context.stroke(
                                Path(ellipseIn: rect),
                                with: .color(FanColor.inkPrimary.opacity((isDragging ? 0.15 : 0.08) / Double(ring))),
                                lineWidth: 1.0
                            )
                        }
                    }

                    // Clear 4-edge axis labels (instantly readable, zero guesswork)
                    VStack {
                        Text("强风")
                        Spacer()
                        Text("轻风")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(FanColor.textTertiary)
                    .padding(.vertical, 6)
                    .allowsHitTesting(false)

                    HStack {
                        Text("平稳")
                        Spacer()
                        Text("起伏")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(FanColor.textTertiary)
                    .padding(.horizontal, 10)
                    .allowsHitTesting(false)

                    // Tactile puck with subtle 4-way directional chevrons when idle
                    ZStack {
                        if !isDragging {
                            Group {
                                Image(systemName: "chevron.up").offset(y: -17)
                                Image(systemName: "chevron.down").offset(y: 17)
                                Image(systemName: "chevron.left").offset(x: -17)
                                Image(systemName: "chevron.right").offset(x: 17)
                            }
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(FanColor.textTertiary.opacity(0.65))
                            .transition(.opacity)
                        }

                        Circle()
                            .fill(FanColor.inkPrimary.opacity(isDragging ? 0.14 : 0.0))
                            .frame(width: 44, height: 44)
                        Circle()
                            .fill(FanColor.inkPrimary)
                            .frame(width: isDragging ? 24 : 20, height: isDragging ? 24 : 20)
                            .shadow(color: FanColor.cardShadow, radius: 6, y: 3)
                        Circle()
                            .fill(FanColor.onInkPrimary)
                            .frame(width: 5.5, height: 5.5)
                    }
                    .position(x: puckX, y: puckY)
                    .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isDragging)

                    // Floating live value pill while dragging
                    if isDragging {
                        Text("中心 \(Int(baseIntensity.rounded()))% · 起伏 ±\(Int(amplitude.rounded()))%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(FanColor.onInkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(FanColor.inkPrimary)
                            .clipShape(Capsule())
                            .position(
                                x: min(max(geo.size.width / 2, 90), geo.size.width - 90),
                                y: puckY > 52 ? 16 : geo.size.height - 16
                            )
                            .transition(.opacity)
                    }
                }
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            isDragging = true
                            let rx = min(1.0, max(0.0, Double((value.location.x - padX) / w)))
                            let ry = min(1.0, max(0.0, Double(1.0 - (value.location.y - padY) / h)))

                            let nextAmp = (minAmp + rx * (maxAmp - minAmp)).rounded()
                            let nextBase = (minBase + ry * (maxBase - minBase)).rounded()

                            let cell = (Int(nextAmp) / 4, Int(nextBase) / 8)
                            if cell != lastHapticCell {
                                FanHaptics.selection()
                                lastHapticCell = cell
                            }

                            if nextAmp != amplitude || nextBase != baseIntensity {
                                amplitude = nextAmp
                                baseIntensity = nextBase
                                onLiveChange()
                            }
                        }
                        .onEnded { _ in
                            isDragging = false
                            lastHapticCell = (-1, -1)
                            FanHaptics.impact(.light)
                            onCommit()
                        }
                )
            }
            .frame(height: 156)
            .background(FanColor.elevatedSurface.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
            )
        }
    }
}

// MARK: - 2. 4-Beat Graphical Wave Rhythm Selector (Tap or Glide Across Visual Wave Cards)

/// 4 tactile visual rhythm tiles showing actual sine-wave density (极缓 / 舒缓 / 轻快 / 密集).
/// Both tapping a tile and sliding horizontally across the 4 tiles work effortlessly.
public struct WaveRhythmPickerView: View {
    @Binding var frequency: Double
    let onLiveChange: () -> Void
    let onCommit: () -> Void

    private let options: [(label: String, cycles: Int, freq: Double)] = [
        ("极缓", 1, 1),
        ("舒缓", 2, 3),
        ("轻快", 4, 6),
        ("密集", 6, 9),
    ]

    public init(
        frequency: Binding<Double>,
        onLiveChange: @escaping () -> Void,
        onCommit: @escaping () -> Void
    ) {
        self._frequency = frequency
        self.onLiveChange = onLiveChange
        self.onCommit = onCommit
    }

    private var selectedOptionIndex: Int {
        let f = frequency
        if f <= 2 { return 0 }
        if f <= 4.5 { return 1 }
        if f <= 7.5 { return 2 }
        return 3
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("起伏快慢")
                .font(.caption.weight(.semibold))
                .foregroundStyle(FanColor.textSecondary)

            HStack(spacing: 8) {
                ForEach(Array(options.enumerated()), id: \.offset) { idx, item in
                    let isSelected = selectedOptionIndex == idx
                    Button {
                        FanHaptics.selection()
                        frequency = item.freq
                        onLiveChange()
                        onCommit()
                    } label: {
                        VStack(spacing: 7) {
                            MiniWaveGlyph(cycles: item.cycles, color: isSelected ? FanColor.onInkPrimary : FanColor.textPrimary)
                                .frame(height: 18)
                            Text(item.label)
                                .font(.caption2.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? FanColor.onInkPrimary : FanColor.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .padding(.horizontal, 6)
                        .background(isSelected ? FanColor.inkPrimary : FanColor.elevatedSurface.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(TactileScaleButtonStyle())
                }
            }
            .animation(.spring(response: 0.26, dampingFraction: 0.82), value: selectedOptionIndex)
        }
    }
}

private struct MiniWaveGlyph: View {
    let cycles: Int
    let color: Color

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let midY = size.height / 2
            let amp = size.height * 0.36
            let steps = 40
            for i in 0...steps {
                let frac = CGFloat(i) / CGFloat(steps)
                let x = 4 + frac * (size.width - 8)
                let y = midY - sin(frac * .pi * 2 * CGFloat(cycles)) * amp
                if i == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - 3. Graphical 4-Step Intensity Meter Cards (Replaces Unintuitive Vertical Knobs)

/// Tap or swipe horizontally across 4 sculpted vertical level bars — zero gesture ambiguity on touchscreens.
public struct GraphicalStepMeterCard: View {
    let title: String
    let levels: [(label: String, value: Double)]
    @Binding var value: Double
    let onLiveChange: () -> Void
    let onCommit: () -> Void

    @State private var lastDraggedIdx: Int = -1

    public init(
        title: String,
        levels: [(label: String, value: Double)],
        value: Binding<Double>,
        onLiveChange: @escaping () -> Void,
        onCommit: @escaping () -> Void
    ) {
        self.title = title
        self.levels = levels
        self._value = value
        self.onLiveChange = onLiveChange
        self.onCommit = onCommit
    }

    private var activeStep: Int {
        var bestIdx = 0
        var bestDist = Double.greatestFiniteMagnitude
        for (idx, item) in levels.enumerated() {
            let d = abs(item.value - value)
            if d < bestDist {
                bestDist = d
                bestIdx = idx
            }
        }
        return bestIdx
    }

    public var body: some View {
        let currentLabel = levels.indices.contains(activeStep) ? levels[activeStep].label : ""

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FanColor.textPrimary)
                Spacer()
                Text(currentLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(FanColor.textSecondary)
            }

            GeometryReader { geo in
                let count = max(1, levels.count)
                let spacing: CGFloat = 6
                let barW = max(8, (geo.size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
                let maxH = geo.size.height

                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(0..<count, id: \.self) { idx in
                        let isLit = idx <= activeStep && !(activeStep == 0 && levels[0].value == 0)
                        let heightRatio = CGFloat(idx + 1) / CGFloat(count)
                        let barH = max(10, maxH * (0.28 + 0.72 * heightRatio))

                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isLit ? FanColor.inkPrimary : FanColor.borderSubtle.opacity(1.6))
                            .frame(width: barW, height: barH)
                            .animation(.spring(response: 0.24, dampingFraction: 0.8), value: activeStep)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            let ratio = min(1.0, max(0.0, gesture.location.x / max(1, geo.size.width)))
                            let idx = min(count - 1, max(0, Int(floor(ratio * CGFloat(count)))))
                            if idx != lastDraggedIdx {
                                lastDraggedIdx = idx
                                FanHaptics.selection()
                                value = levels[idx].value
                                onLiveChange()
                            }
                        }
                        .onEnded { _ in
                            lastDraggedIdx = -1
                            onCommit()
                        }
                )
            }
            .frame(height: 36)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FanColor.elevatedSurface.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
        )
    }
}

// MARK: - 4. Dual-Thumb Visual Wind Range Corridor (Streamlined — Zero Technical Clip/Scale Jargon)

public struct WindRangeBandBarView: View {
    @Binding var lowerBound: Int
    @Binding var upperBound: Int
    let minAllowedFloor: Int
    let onCommit: () -> Void

    @State private var dragTarget: DragTarget?
    @State private var startBounds: (Int, Int)?
    @State private var lastHapticVal: Int = -1

    private enum DragTarget {
        case lower
        case upper
        case band
    }

    public init(
        lowerBound: Binding<Int>,
        upperBound: Binding<Int>,
        minAllowedFloor: Int,
        onCommit: @escaping () -> Void
    ) {
        self._lowerBound = lowerBound
        self._upperBound = upperBound
        self.minAllowedFloor = minAllowedFloor
        self.onCommit = onCommit
    }

    public var body: some View {
        let safeLow = max(minAllowedFloor, min(lowerBound, upperBound - 5))
        let safeHigh = max(safeLow + 5, min(100, upperBound))

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("风速范围")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FanColor.textSecondary)
                Spacer()
                HStack(spacing: 4) {
                    if minAllowedFloor > 0 && safeLow <= minAllowedFloor {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(FanColor.textTertiary)
                    }
                    Text("\(safeLow)% – \(safeHigh)%")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(FanColor.textPrimary)
                }
            }

            GeometryReader { geo in
                let pad: CGFloat = 14
                let trackW = max(1, geo.size.width - pad * 2)
                let lowX = pad + (CGFloat(safeLow) / 100.0) * trackW
                let highX = pad + (CGFloat(safeHigh) / 100.0) * trackW

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(FanColor.elevatedSurface)
                        .frame(height: 10)
                        .padding(.horizontal, pad)

                    Capsule()
                        .fill(FanColor.inkPrimary)
                        .frame(width: max(12, highX - lowX), height: 10)
                        .offset(x: lowX)

                    rangeThumb(isActive: dragTarget == .lower)
                        .position(x: lowX, y: geo.size.height / 2)

                    rangeThumb(isActive: dragTarget == .upper)
                        .position(x: highX, y: geo.size.height / 2)
                }
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if dragTarget == nil {
                                startBounds = (safeLow, safeHigh)
                                let x = value.startLocation.x
                                let distLow = abs(x - lowX)
                                let distHigh = abs(x - highX)
                                if distLow < 28 && distLow <= distHigh {
                                    dragTarget = .lower
                                } else if distHigh < 28 {
                                    dragTarget = .upper
                                } else if x > lowX && x < highX {
                                    dragTarget = .band
                                } else {
                                    dragTarget = distLow < distHigh ? .lower : .upper
                                }
                            }

                            let ratio = min(1.0, max(0.0, Double((value.location.x - pad) / trackW)))
                            let rawPct = Int((ratio * 100.0).rounded())

                            switch dragTarget {
                            case .lower:
                                let next = min(safeHigh - 5, max(minAllowedFloor, rawPct))
                                if next != lowerBound {
                                    lowerBound = next
                                    fireStepHaptic(next)
                                }
                            case .upper:
                                let next = min(100, max(safeLow + 5, rawPct))
                                if next != upperBound {
                                    upperBound = next
                                    fireStepHaptic(next)
                                }
                            case .band:
                                guard let start = startBounds else { return }
                                let deltaPct = Int((Double(value.translation.width / trackW) * 100.0).rounded())
                                let width = start.1 - start.0
                                let clampedLow = min(100 - width, max(minAllowedFloor, start.0 + deltaPct))
                                let clampedHigh = clampedLow + width
                                if clampedLow != lowerBound || clampedHigh != upperBound {
                                    lowerBound = clampedLow
                                    upperBound = clampedHigh
                                    fireStepHaptic(clampedLow)
                                }
                            case nil:
                                break
                            }
                        }
                        .onEnded { _ in
                            dragTarget = nil
                            startBounds = nil
                            lastHapticVal = -1
                            FanHaptics.impact(.light)
                            onCommit()
                        }
                )
            }
            .frame(height: 34)
        }
    }

    private func rangeThumb(isActive: Bool) -> some View {
        Circle()
            .fill(FanColor.cardSurface)
            .frame(width: isActive ? 26 : 22, height: isActive ? 26 : 22)
            .overlay(Circle().strokeBorder(FanColor.inkPrimary, lineWidth: 2.2))
            .shadow(color: FanColor.cardShadow, radius: 6, y: 2)
            .animation(.spring(response: 0.2, dampingFraction: 0.78), value: isActive)
    }

    private func fireStepHaptic(_ val: Int) {
        if val / 5 != lastHapticVal || val == minAllowedFloor || val == 100 {
            FanHaptics.selection()
            lastHapticVal = val / 5
        }
    }
}
