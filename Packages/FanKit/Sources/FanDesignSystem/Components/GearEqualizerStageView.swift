import SwiftUI

/// Sculptural 4-pillar tactile wind equalizer replacing 4 separate sliders.
/// - Drag any pillar vertically to tune its gear speed (1%–100%).
/// - Swipe smoothly across all 4 pillars in a single fluid stroke to sculpt the full progression curve.
/// - Domino collision physics automatically keeps Gear 1 ≤ Gear 2 ≤ Gear 3 ≤ Gear 4 (impossible to create invalid order!).
/// - Optional live-audition callback lets users feel the exact breeze on the real fan while dragging.
public struct GearEqualizerStageView: View {
    let speeds: [Int]
    let currentGear: Int?
    let isConnected: Bool
    let isLiveAuditionEnabled: Bool
    let onUpdateSpeeds: ([Int]) -> Void
    let onCommitSpeeds: (([Int], Int?) -> Void)?
    let onAuditionSpeed: ((Int, Int) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeIndex: Int?
    @State private var lastHapticValue: Int = -1
    @State private var hasAppeared = false

    private let gearNames = ["微风", "柔风", "清风", "强风"]

    public init(
        speeds: [Int],
        currentGear: Int? = nil,
        isConnected: Bool = false,
        isLiveAuditionEnabled: Bool = false,
        onUpdateSpeeds: @escaping ([Int]) -> Void,
        onCommitSpeeds: (([Int], Int?) -> Void)? = nil,
        onAuditionSpeed: ((Int, Int) -> Void)? = nil
    ) {
        self.speeds = speeds.count == 4 ? speeds : [25, 40, 60, 100]
        self.currentGear = currentGear
        self.isConnected = isConnected
        self.isLiveAuditionEnabled = isLiveAuditionEnabled
        self.onUpdateSpeeds = onUpdateSpeeds
        self.onCommitSpeeds = onCommitSpeeds
        self.onAuditionSpeed = onAuditionSpeed
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Interactive 4-Pillar Equalizer Chamber
            GeometryReader { geo in
                let totalW = geo.size.width
                let chamberH = geo.size.height
                let topPad: CGFloat = 28
                let bottomPad: CGFloat = 34
                let usableH = max(40, chamberH - topPad - bottomPad)
                let colCount = 4
                let spacing: CGFloat = 12
                let sideInset: CGFloat = 10
                let colW = max(24, (totalW - sideInset * 2 - spacing * CGFloat(colCount - 1)) / CGFloat(colCount))

                ZStack(alignment: .topLeading) {
                    // 1. Subtle architectural reference lines + tension progression spline across pillar tops
                    Canvas { context, size in
                        // Reference bands at 25%, 50%, 75%
                        for level in [25, 50, 75] {
                            let y = topPad + usableH * (1.0 - CGFloat(level) / 100.0)
                            var line = Path()
                            line.move(to: CGPoint(x: sideInset, y: y))
                            line.addLine(to: CGPoint(x: size.width - sideInset, y: y))
                            context.stroke(
                                line,
                                with: .color(FanColor.borderSubtle),
                                style: StrokeStyle(lineWidth: 0.75, dash: [2, 4])
                            )
                        }

                        // Smooth tension spline connecting the 4 pillar crowns
                        var crowns: [CGPoint] = []
                        for i in 0..<4 {
                            let cx = sideInset + CGFloat(i) * (colW + spacing) + colW / 2
                            let cy = topPad + usableH * (1.0 - CGFloat(speeds[i]) / 100.0)
                            crowns.append(CGPoint(x: cx, y: cy))
                        }

                        if crowns.count == 4 {
                            var curve = Path()
                            curve.move(to: crowns[0])
                            for i in 1..<crowns.count {
                                let p0 = crowns[i - 1]
                                let p1 = crowns[i]
                                let midX = (p0.x + p1.x) / 2
                                curve.addCurve(
                                    to: p1,
                                    control1: CGPoint(x: midX, y: p0.y),
                                    control2: CGPoint(x: midX, y: p1.y)
                                )
                            }
                            context.stroke(
                                curve,
                                with: .color(FanColor.inkPrimary.opacity(0.24)),
                                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3])
                            )
                        }
                    }

                    // 2. Four sculpted tactile ceramic wind pillars
                    HStack(spacing: spacing) {
                        ForEach(0..<4, id: \.self) { idx in
                            let val = speeds[idx]
                            let isActive = activeIndex == idx
                            let isCurrentRunning = (activeIndex == nil) && (currentGear == idx + 1)
                            let frac = CGFloat(val) / 100.0
                            let barH = max(24, usableH * frac)

                            VStack(spacing: 0) {
                                // Floating percentage pill right above pillar crown
                                Text("\(val)%")
                                    .font(.system(size: isActive ? 13 : 11, weight: isActive ? .bold : .semibold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(isActive ? FanColor.onInkPrimary : FanColor.textPrimary)
                                    .padding(.horizontal, isActive ? 8 : 4)
                                    .padding(.vertical, isActive ? 3 : 1)
                                    .background(isActive ? FanColor.inkPrimary : Color.clear)
                                    .clipShape(Capsule())
                                    .frame(height: topPad, alignment: .bottom)
                                    .padding(.bottom, 4)

                                // Pillar track + sculpted rising monolith
                                ZStack(alignment: .bottom) {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(FanColor.elevatedSurface.opacity(0.75))
                                        .frame(width: colW, height: usableH)

                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(pillarFill(index: idx, isActive: isActive))
                                        .frame(width: colW, height: (hasAppeared || reduceMotion) ? barH : max(18, barH * 0.45))
                                        .animation(
                                            .spring(response: 0.42, dampingFraction: 0.72).delay(hasAppeared ? 0 : Double(idx) * 0.05),
                                            value: hasAppeared
                                        )
                                        .overlay(alignment: .top) {
                                            // Precision tactile grip notch on pillar top
                                            Capsule()
                                                .fill(FanColor.onInkPrimary.opacity(isActive ? 0.85 : 0.45))
                                                .frame(width: min(20, colW * 0.36), height: 3)
                                                .padding(.top, 7)
                                        }
                                        .shadow(
                                            color: isActive ? FanColor.cardShadow : .clear,
                                            radius: 8,
                                            y: 3
                                        )
                                }
                                .frame(height: usableH)

                                // Pillar footer label
                                VStack(spacing: 1) {
                                    Text("\(idx + 1) 挡")
                                        .font(.system(size: 11, weight: (isActive || isCurrentRunning) ? .semibold : .medium, design: .rounded))
                                        .foregroundStyle((isActive || isCurrentRunning) ? FanColor.textPrimary : FanColor.textSecondary)
                                    Text(isCurrentRunning ? "当前" : gearNames[idx])
                                        .font(.system(size: 9, weight: isCurrentRunning ? .semibold : .regular))
                                        .foregroundStyle(isCurrentRunning ? FanColor.textPrimary.opacity(0.72) : FanColor.textTertiary)
                                }
                                .frame(height: bottomPad - 4, alignment: .bottom)
                            }
                            .frame(width: colW)
                            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: val)
                            .animation(.easeOut(duration: 0.16), value: isActive)
                        }
                    }
                    .padding(.horizontal, sideInset)
                }
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            let xRel = value.location.x - sideInset
                            let stride = colW + spacing
                            let rawCol = Int(floor((xRel + spacing / 2) / max(1, stride)))
                            let col = min(3, max(0, rawCol))

                            let yRel = min(max(value.location.y - topPad, 0), usableH)
                            let pct = min(100, max(1, Int(((1.0 - yRel / usableH) * 100.0).rounded())))

                            if activeIndex != col {
                                activeIndex = col
                                FanHaptics.selection()
                            }

                            let updated = applyDominoPhysics(to: speeds, draggingIndex: col, targetValue: pct)
                            if updated != speeds {
                                if pct / 5 != lastHapticValue || pct == 1 || pct == 100 {
                                    FanHaptics.selection()
                                    lastHapticValue = pct / 5
                                }
                                onUpdateSpeeds(updated)
                                if isLiveAuditionEnabled && isConnected {
                                    onAuditionSpeed?(col + 1, updated[col])
                                }
                            }
                        }
                        .onEnded { _ in
                            let releasedGear = activeIndex.map { $0 + 1 }
                            activeIndex = nil
                            lastHapticValue = -1
                            FanHaptics.impact(.light)
                            onCommitSpeeds?(speeds, releasedGear)
                        }
                )
            }
            .frame(height: 224)
            .padding(.vertical, 8)
            .background(FanColor.elevatedSurface.opacity(0.32))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onAppear {
                if !hasAppeared {
                    hasAppeared = true
                }
            }
        }
    }

    private func pillarFill(index: Int, isActive: Bool) -> Color {
        if isActive { return FanColor.inkPrimary }
        switch index {
        case 0: return FanColor.inkPrimary.opacity(0.42)
        case 1: return FanColor.inkPrimary.opacity(0.60)
        case 2: return FanColor.inkPrimary.opacity(0.78)
        default: return FanColor.inkPrimary.opacity(0.95)
        }
    }

    /// Monotonic Domino Physics: pushing a lower gear upward smoothly nudges higher gears up,
    /// and pulling a higher gear downward nudges lower gears down — invalid order is impossible!
    private func applyDominoPhysics(to current: [Int], draggingIndex idx: Int, targetValue: Int) -> [Int] {
        var next = current
        let clamped = min(100, max(1, targetValue))
        next[idx] = clamped

        // Push higher gears up if dragged gear exceeds them
        if idx < 3 {
            for j in (idx + 1)...3 {
                if next[j] < next[j - 1] {
                    next[j] = next[j - 1]
                }
            }
        }
        // Push lower gears down if dragged gear drops below them
        if idx > 0 {
            for j in stride(from: idx - 1, through: 0, by: -1) {
                if next[j] > next[j + 1] {
                    next[j] = next[j + 1]
                }
            }
        }
        return next
    }
}
