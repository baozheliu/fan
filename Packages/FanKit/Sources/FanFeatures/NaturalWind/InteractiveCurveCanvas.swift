import FanDesignSystem
import FanDomain
import SwiftUI

/// Interactive 128-point natural wind curve canvas supporting 120fps local-state freehand drawing
/// (zero parent view invalidation while dragging; commits once on finger lift).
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
        height: CGFloat = 188,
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

    public var body: some View {
        let displayPoints = renderedPoints
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let plotInsets = EdgeInsets(top: 16, leading: 36, bottom: 22, trailing: 14)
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

                        // Minimal horizontal reference lines
                        let yLevels = [100, 50, 0]
                        for level in yLevels {
                            let y = rect.maxY - (CGFloat(level) / 100.0) * rect.height
                            var grid = Path()
                            grid.move(to: CGPoint(x: rect.minX, y: y))
                            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
                            context.stroke(
                                grid,
                                with: .color(FanColor.borderSubtle),
                                style: StrokeStyle(lineWidth: 1, dash: level == 0 ? [] : [3, 4])
                            )
                            let label = Text("\(level)%")
                                .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundColor(FanColor.textTertiary)
                            context.draw(label, at: CGPoint(x: 16, y: y), anchor: .center)
                        }

                        // Subtle time rhythm markers along the bottom
                        let count = max(2, displayPoints.count)
                        let ticks: [(Int, String)] = [(1, "0%"), (64, "50%"), (count, "100%")]
                        for (tick, text) in ticks {
                            let x = rect.minX + (CGFloat(tick - 1) / CGFloat(count - 1)) * rect.width
                            let label = Text(text)
                                .font(.system(size: 9, design: .rounded).monospacedDigit())
                                .foregroundColor(FanColor.textTertiary)
                            context.draw(label, at: CGPoint(x: x, y: rect.maxY + 11), anchor: .center)
                        }

                        guard displayPoints.count >= 2 else { return }

                        // Smooth waveform path using quadratic midpoint smoothing
                        var linePath = Path()
                        var coords: [CGPoint] = []
                        coords.reserveCapacity(displayPoints.count)
                        for (idx, value) in displayPoints.enumerated() {
                            let x = rect.minX + (CGFloat(idx) / CGFloat(displayPoints.count - 1)) * rect.width
                            let y = rect.maxY - (CGFloat(value) / 100.0) * rect.height
                            coords.append(CGPoint(x: x, y: y))
                        }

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
                                    FanColor.curveGreen.opacity(0.24),
                                    FanColor.curveGreen.opacity(0.02),
                                ]),
                                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                            )
                        )

                        context.stroke(
                            linePath,
                            with: .color(FanColor.curveGreen),
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                        )

                        // Live measured horizontal speed reference
                        if let liveSpeed = liveSpeedPercent {
                            let clampedSpeed = min(100, max(0, liveSpeed))
                            let liveY = rect.maxY - (CGFloat(clampedSpeed) / 100.0) * rect.height
                            var hLine = Path()
                            hLine.move(to: CGPoint(x: rect.minX, y: liveY))
                            hLine.addLine(to: CGPoint(x: rect.maxX, y: liveY))
                            context.stroke(
                                hLine,
                                with: .color(FanColor.accent.opacity(0.55)),
                                style: StrokeStyle(lineWidth: 1.2, dash: [4, 4])
                            )
                        }

                        // Live playback cursor dot
                        if let playIdx = livePlaybackIndex, playIdx >= 0, playIdx < coords.count {
                            let pt = coords[playIdx]

                            var playLine = Path()
                            playLine.move(to: CGPoint(x: pt.x, y: rect.minY))
                            playLine.addLine(to: CGPoint(x: pt.x, y: rect.maxY))
                            context.stroke(playLine, with: .color(FanColor.accent.opacity(0.45)), lineWidth: 1.2)

                            let halo = CGRect(x: pt.x - 8, y: pt.y - 8, width: 16, height: 16)
                            context.fill(Path(ellipseIn: halo), with: .color(FanColor.accent.opacity(0.20)))

                            let dot = CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9)
                            context.fill(Path(ellipseIn: dot), with: .color(FanColor.cardSurface))
                            context.stroke(Path(ellipseIn: dot), with: .color(FanColor.accent), lineWidth: 2.2)
                        }

                        // Active finger drawing indicator
                        if let active = activeIndicator, active.index < displayPoints.count {
                            let x = rect.minX + (CGFloat(active.index) / CGFloat(displayPoints.count - 1)) * rect.width
                            let y = rect.maxY - (CGFloat(active.value) / 100.0) * rect.height
                            var vLine = Path()
                            vLine.move(to: CGPoint(x: x, y: rect.minY))
                            vLine.addLine(to: CGPoint(x: x, y: rect.maxY))
                            context.stroke(vLine, with: .color(FanColor.inkPrimary.opacity(0.28)), lineWidth: 1)

                            let dotRect = CGRect(x: x - 5, y: y - 5, width: 10, height: 10)
                            context.fill(Path(ellipseIn: dotRect), with: .color(FanColor.cardSurface))
                            context.stroke(Path(ellipseIn: dotRect), with: .color(FanColor.curveGreen), lineWidth: 2.5)
                        }
                    }
                    .drawingGroup()

                    if let active = activeIndicator {
                        Text("\(active.value)%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(FanColor.onInkPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(FanColor.inkPrimary)
                            .clipShape(Capsule())
                            .padding(.top, 8)
                            .padding(.trailing, 10)
                    } else if let liveSpeed = liveSpeedPercent {
                        Text("实时 \(liveSpeed)%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(FanColor.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(FanColor.accentSoft)
                            .clipShape(Capsule())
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
            .background(FanColor.elevatedSurface.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text(isDrawingEnabled ? "手指在上方滑动即可绘制风速曲线，松手自动生效" : "画板已锁定，点击右上角图标可重新编辑")
                .font(.caption)
                .foregroundStyle(FanColor.textTertiary)
        }
    }
}
