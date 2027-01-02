import SwiftUI

/// Machined horizontal precision tick ruler with authentic physical momentum inertia,
/// edge rubber-banding, live coasting haptic clicks, and magnetic snap-to-tick settling.
public struct TactileScaleRulerView: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let majorInterval: Int
    let tickSpacing: CGFloat
    let labelFormatter: ((Double) -> String)?
    let onCommit: (Double) -> Void

    @State private var visualStep: Double = 0
    @State private var dragStartStep: Double?
    @State private var lastDragX: CGFloat?
    @State private var lastDragTime: Date?
    @State private var pointerVelocityStepsPerSec: Double = 0
    @State private var lastHapticStep: Int = -1
    @State private var inertiaTask: Task<Void, Never>?
    @State private var isInteracting = false

    public init(
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double = 1,
        majorInterval: Int = 5,
        tickSpacing: CGFloat = 12,
        labelFormatter: ((Double) -> String)? = nil,
        onCommit: @escaping (Double) -> Void
    ) {
        self._value = value
        self.range = range
        self.step = max(0.1, step)
        self.majorInterval = max(1, majorInterval)
        self.tickSpacing = tickSpacing
        self.labelFormatter = labelFormatter
        self.onCommit = onCommit
        self._visualStep = State(initialValue: (value.wrappedValue - range.lowerBound) / max(0.1, step))
    }

    private var totalSteps: Int {
        max(1, Int(((range.upperBound - range.lowerBound) / step).rounded()))
    }

    private func stepForValue(_ v: Double) -> Double {
        (v - range.lowerBound) / step
    }

    private func valueForStep(_ s: Double) -> Double {
        let clamped = min(Double(totalSteps), max(0, s.rounded()))
        return range.lowerBound + clamped * step
    }

    /// Subtle iOS-style rubber-band resistance beyond [0, totalSteps].
    private func applyRubberBand(_ rawStep: Double) -> Double {
        let maxS = Double(totalSteps)
        if rawStep < 0 {
            let overscroll = -rawStep
            return -(overscroll * 0.28) / (1.0 + overscroll * 0.12)
        }
        if rawStep > maxS {
            let overscroll = rawStep - maxS
            return maxS + (overscroll * 0.28) / (1.0 + overscroll * 0.12)
        }
        return rawStep
    }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let centerX = w / 2

            ZStack {
                // Machined drum ticks tracking continuous sub-tick `visualStep`
                Canvas { context, size in
                    let midX = size.width / 2
                    let visibleHalfTicks = Int(ceil((size.width / 2) / tickSpacing)) + 3
                    let centerStep = Int(visualStep.rounded())
                    let startTick = max(0, centerStep - visibleHalfTicks)
                    let endTick = min(totalSteps, centerStep + visibleHalfTicks)

                    guard startTick <= endTick else { return }

                    for i in startTick...endTick {
                        let offset = (Double(i) - visualStep) * Double(tickSpacing)
                        let x = midX + CGFloat(offset)
                        let distRatio = min(1.0, abs(x - midX) / (size.width * 0.48))
                        let alpha = max(0.0, 1.0 - pow(distRatio, 1.65))

                        let isMajor = (i % majorInterval == 0)
                        let distToCenter = abs(Double(i) - visualStep)
                        let proximityBoost = max(0.0, 1.0 - distToCenter * 0.45)
                        let tickH: CGFloat = (isMajor ? 22 : 12) + CGFloat(proximityBoost * 3.0)
                        let baseY: CGFloat = size.height - 20

                        var path = Path()
                        path.move(to: CGPoint(x: x, y: baseY - tickH))
                        path.addLine(to: CGPoint(x: x, y: baseY))

                        let baseAlpha = isMajor ? 0.68 : 0.28
                        context.stroke(
                            path,
                            with: .color(FanColor.inkPrimary.opacity(min(1.0, (baseAlpha + proximityBoost * 0.25)) * alpha)),
                            style: StrokeStyle(lineWidth: isMajor ? 1.55 : 1.05, lineCap: .round)
                        )

                        if isMajor, let labelFormatter {
                            let val = range.lowerBound + Double(i) * step
                            let text = Text(labelFormatter(val))
                                .font(.system(size: 9, weight: distToCenter < 0.5 ? .semibold : .medium, design: .rounded).monospacedDigit())
                                .foregroundColor(FanColor.textTertiary.opacity(alpha))
                            context.draw(text, at: CGPoint(x: x, y: size.height - 8), anchor: .center)
                        }
                    }
                }

                // Stationary precision center needle
                VStack(spacing: 0) {
                    Circle()
                        .fill(FanColor.inkPrimary)
                        .frame(width: isInteracting ? 6 : 5, height: isInteracting ? 6 : 5)
                    Capsule()
                        .fill(FanColor.inkPrimary)
                        .frame(width: 2, height: 28)
                }
                .position(x: centerX, y: h - 34)
                .animation(.spring(response: 0.2, dampingFraction: 0.8), value: isInteracting)
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { gesture in
                        inertiaTask?.cancel()
                        inertiaTask = nil
                        isInteracting = true

                        let now = Date()
                        if dragStartStep == nil {
                            dragStartStep = visualStep
                            lastDragX = gesture.location.x
                            lastDragTime = now
                            pointerVelocityStepsPerSec = 0
                            lastHapticStep = Int(visualStep.rounded())
                        } else if let prevX = lastDragX, let prevT = lastDragTime {
                            let dt = now.timeIntervalSince(prevT)
                            if dt > 0.002 {
                                let instantVel = -Double((gesture.location.x - prevX) / tickSpacing) / dt
                                // Exponential low-pass filter for smooth physical launch velocity
                                pointerVelocityStepsPerSec = pointerVelocityStepsPerSec * 0.45 + instantVel * 0.55
                                lastDragX = gesture.location.x
                                lastDragTime = now
                            }
                        }

                        let base = dragStartStep ?? visualStep
                        let rawNext = base - Double(gesture.translation.width / tickSpacing)
                        let banded = applyRubberBand(rawNext)
                        visualStep = banded

                        let clampedIdx = min(totalSteps, max(0, Int(banded.rounded())))
                        if clampedIdx != lastHapticStep {
                            fireTickHaptic(for: clampedIdx)
                            lastHapticStep = clampedIdx
                            value = valueForStep(Double(clampedIdx))
                        }
                    }
                    .onEnded { gesture in
                        let predictedExtraSteps = -Double((gesture.predictedEndTranslation.width - gesture.translation.width) / tickSpacing)
                        var launchVel = pointerVelocityStepsPerSec
                        // Blend SwiftUI's gesture velocity estimate when quick flicks happen
                        if abs(predictedExtraSteps) > 0.4 && abs(launchVel) < abs(predictedExtraSteps * 4.0) {
                            launchVel = predictedExtraSteps * 4.2
                        }
                        launchVel = min(140, max(-140, launchVel))

                        dragStartStep = nil
                        lastDragX = nil
                        lastDragTime = nil
                        pointerVelocityStepsPerSec = 0

                        startInertiaDeceleration(initialVelocity: launchVel)
                    }
            )
        }
        .frame(height: 64)
        .background(FanColor.elevatedSurface.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear {
            visualStep = stepForValue(value)
            lastHapticStep = Int(visualStep.rounded())
        }
        .onChange(of: value) { _, newValue in
            if !isInteracting && inertiaTask == nil {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                    visualStep = stepForValue(newValue)
                }
                lastHapticStep = Int(stepForValue(newValue).rounded())
            }
        }
        .onDisappear {
            inertiaTask?.cancel()
            inertiaTask = nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("精密刻度尺")
        .accessibilityValue(labelFormatter?(value) ?? "\(Int(value.rounded()))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                let next = min(range.upperBound, value + step)
                value = next
                onCommit(next)
            case .decrement:
                let next = max(range.lowerBound, value - step)
                value = next
                onCommit(next)
            @unknown default:
                break
            }
        }
    }

    private func fireTickHaptic(for stepIndex: Int) {
        if stepIndex % majorInterval == 0 || stepIndex == 0 || stepIndex == totalSteps {
            FanHaptics.impact(.light)
        } else {
            FanHaptics.selection()
        }
    }

    /// Drives smooth physical coasting with exponential friction, boundary spring-back,
    /// live haptic ticks on every crossed notch, and magnetic snapping to the nearest integer step.
    private func startInertiaDeceleration(initialVelocity: Double) {
        inertiaTask?.cancel()
        inertiaTask = Task { @MainActor in
            var pos = visualStep
            var vel = initialVelocity
            let maxS = Double(totalSteps)
            let friction: Double = 4.6 // smooth iOS-like coasting decay
            let dt: Double = 1.0 / 60.0

            // Phase 1: Coasting deceleration with viscous friction
            while !Task.isCancelled && abs(vel) > 0.65 {
                pos += vel * dt
                vel *= exp(-friction * dt)

                // Soft spring bounce back if coasting hits boundaries
                if pos < 0 {
                    pos = 0
                    vel = 0
                    FanHaptics.impact(.light)
                    break
                } else if pos > maxS {
                    pos = maxS
                    vel = 0
                    FanHaptics.impact(.light)
                    break
                }

                visualStep = pos
                let idx = min(totalSteps, max(0, Int(pos.rounded())))
                if idx != lastHapticStep {
                    fireTickHaptic(for: idx)
                    lastHapticStep = idx
                    value = valueForStep(Double(idx))
                }

                try? await Task.sleep(for: .milliseconds(16))
            }

            guard !Task.isCancelled else { return }

            // Phase 2: Magnetic snap to nearest clean tick
            let targetStep = min(maxS, max(0, pos.rounded()))
            var snapPos = pos
            for _ in 0..<12 {
                if Task.isCancelled { return }
                let diff = targetStep - snapPos
                if abs(diff) < 0.015 { break }
                snapPos += diff * 0.36
                visualStep = snapPos
                try? await Task.sleep(for: .milliseconds(14))
            }

            guard !Task.isCancelled else { return }
            visualStep = targetStep
            let finalIdx = Int(targetStep)
            if finalIdx != lastHapticStep {
                fireTickHaptic(for: finalIdx)
                lastHapticStep = finalIdx
            }
            let finalVal = valueForStep(targetStep)
            value = finalVal
            isInteracting = false
            inertiaTask = nil
            onCommit(finalVal)
        }
    }
}
