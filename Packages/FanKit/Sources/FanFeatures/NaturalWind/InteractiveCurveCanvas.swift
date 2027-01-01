import FanDesignSystem
import FanDomain
import SwiftUI

/// Interactive 128-point natural wind curve canvas with silky visual interpolation,
/// human-friendly wind-feel guides, and 120fps local-state freehand drawing.
public struct InteractiveCurveCanvas: View {
    let points: [Int]
    let minValue: Int
    let maxValue: Int
    let height: CGFloat
    let isDrawingEnabled: Bool
    let livePlaybackIndex: Int?
    let liveSpeedPercent: Int?
    let onCommitPoints: ([Int]) -> Void

    @State private var localPoints: [Int]?
    @State private var lastDragIndex: Int?
    @State private var lastDragValue: Int?
    @State private var activeIndicator: (index: Int, value: Int)?
    @State private var lastHapticDecade: Int = -1

    public init(
        points: [Int],
        minValue: Int = 0,
        maxValue: Int = 100,
        height: CGFloat = 192,
        isDrawingEnabled: Bool = true,
        livePlaybackIndex: Int? = nil,
        liveSpeedPercent: Int? = nil,
        onCommitPoints: @escaping ([Int]) -> Void
    ) {
        self.points = points
        self.minValue = minValue
        self.maxValue = maxValue
        self.height = height
        self.isDrawingEnabled = isDrawingEnabled
        self.livePlaybackIndex = livePlaybackIndex
        self.liveSpeedPercent = liveSpeedPercent
        self.onCommitPoints = onCommitPoints
    }

    private var renderedPoints: [Int] {
        localPoints ?? points
    }

    private func windFeelName(for pct: Int) -> String {
        switch pct {
        case 0: "停顿"
        case 1...25: "微风"
        case 26...50: "柔风"
        case 51...78: "清风"
        default: "强风"
        }
    }

    /// Lightweight visual smoothing pass so 128 discrete bytes flow like silk on screen
    /// without altering the underlying hardware data.
    private func visualSmoothedValues(_ source: [Int]) -> [Double] {
        guard source.count >= 5 else { return source.map(Double.init) }
        let n = source.count
        var result = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let p2 = Double(source[max(0, i - 2)])
            let p1 = Double(source[max(0, i - 1)])
            let c  = Double(source[i])
            let n1 = Double(source[min(n - 1, i + 1)])
            let n2 = Double(source[min(n - 1, i + 2)])
            result[i] = p2 * 0.10 + p1 * 0.22 + c * 0.36 + n1 * 0.22 + n2 * 0.10
        }
        return result
    }

    public var body: some View {
        let displayPoints = renderedPoints
        let smoothed = visualSmoothedValues(displayPoints)
        let minP = displayPoints.min() ?? 0
        let maxP = displayPoints.max() ?? 0
        let avgP = displayPoints.isEmpty ? 0 : Int((Double(displayPoints.reduce(0, +)) / Double(displayPoints.count)).rounded())

        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                let plotInsets = EdgeInsets(top: 16, leading: 36, bottom: 18, trailing: 12)
                let plotWidth = max(1, geo.size.width - plotInsets.leading - plotInsets.trailing)
                let plotHeight = max(1, geo.size.height - plotInsets.top - plotInsets.bottom)

                ZStack(alignment: .topTrailing) {
                    Canvas { context, size in
                        let rect = CGRect(
                            x: plotInsets.leading,
                            y: plotInsets.top,
                            width: size.width - plotInsets.leading - plotInsets.trailing,
                            height: size.height - plotInsets.top - plotInsets.bottom
                        )

                        // Human-friendly wind feel reference bands
                        let guides: [(level: Int, label: String)] = [
                            (85, "强风"),
                            (50, "柔风"),
                            (20, "微风"),
                        ]
                        for guide in guides {
                            let y = rect.maxY - (CGFloat(guide.level) / 100.0) * rect.height
                            var grid = Path()
                            grid.move(to: CGPoint(x: rect.minX, y: y))
                            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
                            context.stroke(
                                grid,
                                with: .color(FanColor.borderSubtle),
                                style: StrokeStyle(lineWidth: 0.9, dash: [2, 4])
                            )
                            let label = Text(guide.label)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(FanColor.textTertiary)
                            context.draw(label, at: CGPoint(x: 16, y: y), anchor: .center)
                        }

                        // Subtle baseline
                        var base = Path()
                        base.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                        base.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                        context.stroke(base, with: .color(FanColor.borderSubtle), lineWidth: 0.8)

                        guard smoothed.count >= 2 else { return }

                        // Subsample every 2nd point for extra-silky quadratic spline
                        var coords: [CGPoint] = []
                        let step = 2
                        var idx = 0
                        while idx < smoothed.count {
                            let x = rect.minX + (CGFloat(idx) / CGFloat(smoothed.count - 1)) * rect.width
                            let y = rect.maxY - (CGFloat(smoothed[idx]) / 100.0) * rect.height
                            coords.append(CGPoint(x: x, y: y))
                            idx += step
                        }
                        if let lastVal = smoothed.last {
                            let lastPt = CGPoint(x: rect.maxX, y: rect.maxY - (CGFloat(lastVal) / 100.0) * rect.height)
                            if coords.last != lastPt { coords.append(lastPt) }
                        }

                        var linePath = Path()
                        linePath.move(to: coords[0])
                        for i in 1..<coords.count {
                            let prev = coords[i - 1]
                            let curr = coords[i]
                            let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
                            linePath.addQuadCurve(to: mid, control: prev)
                        }
                        if let last = coords.last {
                            linePath.addLine(to: last)
                        }

                        var fillPath = linePath
                        fillPath.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                        fillPath.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                        fillPath.closeSubpath()

                        context.fill(
                            fillPath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    FanColor.inkPrimary.opacity(0.14),
                                    FanColor.inkPrimary.opacity(0.01),
                                ]),
                                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                            )
                        )

                        context.stroke(
                            linePath,
                            with: .color(FanColor.inkPrimary),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                        )

                        // Live playback cursor
                        if let playIdx = livePlaybackIndex, playIdx >= 0, playIdx < smoothed.count {
                            let x = rect.minX + (CGFloat(playIdx) / CGFloat(smoothed.count - 1)) * rect.width
                            let y = rect.maxY - (CGFloat(smoothed[playIdx]) / 100.0) * rect.height

                            var playLine = Path()
                            playLine.move(to: CGPoint(x: x, y: rect.minY))
                            playLine.addLine(to: CGPoint(x: x, y: rect.maxY))
                            context.stroke(playLine, with: .color(FanColor.inkPrimary.opacity(0.28)), lineWidth: 1)

                            let halo = CGRect(x: x - 8, y: y - 8, width: 16, height: 16)
                            context.fill(Path(ellipseIn: halo), with: .color(FanColor.inkPrimary.opacity(0.16)))

                            let dot = CGRect(x: x - 4.5, y: y - 4.5, width: 9, height: 9)
                            context.fill(Path(ellipseIn: dot), with: .color(FanColor.cardSurface))
                            context.stroke(Path(ellipseIn: dot), with: .color(FanColor.inkPrimary), lineWidth: 2.2)
                        }

                        // Active drawing reticle
                        if let active = activeIndicator, active.index < displayPoints.count {
                            let x = rect.minX + (CGFloat(active.index) / CGFloat(displayPoints.count - 1)) * rect.width
                            let y = rect.maxY - (CGFloat(active.value) / 100.0) * rect.height
                            var vLine = Path()
                            vLine.move(to: CGPoint(x: x, y: rect.minY))
                            vLine.addLine(to: CGPoint(x: x, y: rect.maxY))
                            context.stroke(vLine, with: .color(FanColor.inkPrimary.opacity(0.22)), lineWidth: 1)

                            let dotRect = CGRect(x: x - 5, y: y - 5, width: 10, height: 10)
                            context.fill(Path(ellipseIn: dotRect), with: .color(FanColor.cardSurface))
                            context.stroke(Path(ellipseIn: dotRect), with: .color(FanColor.inkPrimary), lineWidth: 2.4)
                        }
                    }
                    .drawingGroup()

                    if let active = activeIndicator {
                        Text("\(windFeelName(for: active.value)) · \(active.value)%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(FanColor.onInkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(FanColor.inkPrimary)
                            .clipShape(Capsule())
                            .padding(.top, 8)
                            .padding(.trailing, 10)
                    } else if let liveSpeed = liveSpeedPercent {
                        Text("实时 \(liveSpeed)%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(FanColor.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(FanColor.cardSurface)
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(FanColor.borderSubtle, lineWidth: 0.6))
                            .padding(.top, 8)
                            .padding(.trailing, 10)
                    }
                }
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard isDrawingEnabled, !points.isEmpty else { return }
                            var working = localPoints ?? points
                            let localX = min(max(value.location.x - plotInsets.leading, 0), plotWidth)
                            let localY = min(max(value.location.y - plotInsets.top, 0), plotHeight)
                            let ratioX = localX / plotWidth
                            let ratioY = 1.0 - (localY / plotHeight)

                            let idx = Int((ratioX * CGFloat(working.count - 1)).rounded())
                            let pct = max(minValue, min(maxValue, Int((ratioY * 100.0).rounded())))

                            let decade = pct / 10
                            if decade != lastHapticDecade {
                                FanHaptics.selection()
                                lastHapticDecade = decade
                            }

                            let prevIdx = lastDragIndex ?? idx
                            let prevVal = lastDragValue ?? pct
                            CurveGenerator.interpolateStroke(
                                in: &working,
                                fromIndex: prevIdx,
                                fromValue: prevVal,
                                toIndex: idx,
                                toValue: pct,
                                minValue: minValue,
                                maxValue: maxValue
                            )
                            localPoints = working
                            lastDragIndex = idx
                            lastDragValue = pct
                            activeIndicator = (idx, pct)
                        }
                        .onEnded { _ in
                            let committed = localPoints
                            localPoints = nil
                            lastDragIndex = nil
                            lastDragValue = nil
                            activeIndicator = nil
                            lastHapticDecade = -1
                            if let committed {
                                FanHaptics.impact(.light)
                                onCommitPoints(committed)
                            }
                        }
                )
            }
            .frame(height: height)
            .background(FanColor.elevatedSurface.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            // Quiet range telemetry strip
            HStack {
                Text(isDrawingEnabled ? "滑动曲线自由绘制，松手自动生效" : "画板已锁定，点击右上角切换编辑")
                    .font(.caption2)
                    .foregroundStyle(FanColor.textTertiary)
                Spacer()
                Text("\(minP)% – \(maxP)% · 均 \(avgP)%")
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(FanColor.textSecondary)
            }
        }
    }
}
