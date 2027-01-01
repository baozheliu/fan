import Foundation

/// Deterministic / random 128-point natural wind waveform generator and freehand stroke interpolator.
public enum CurveGenerator {
    /// Generates a smooth, natural wind curve using multi-harmonic waves + subtle jitter + organic gusts.
    public static func generate(
        config: WindCurveGeneratorConfig,
        seed: UInt64? = nil
    ) -> NaturalWindCurve {
        let count = max(2, min(128, config.pointCount))
        let lower = max(0, min(100, config.lowerBound))
        let upper = max(lower, min(100, config.upperBound))

        var rng = SeededGenerator(seed: seed ?? UInt64.random(in: 1...UInt64.max))
        let phase1 = rng.nextUnitDouble() * 2.0 * .pi
        let phase2 = rng.nextUnitDouble() * 2.0 * .pi
        let gustCenter = 0.2 + rng.nextUnitDouble() * 0.6
        let gustWidth = 0.08 + rng.nextUnitDouble() * 0.08

        var raw = [Double](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / Double(count - 1)
            let primary = sin(2.0 * .pi * config.frequency * t + phase1) * config.amplitude
            let harmonic = sin(2.0 * .pi * (config.frequency * 2.15) * t + phase2) * (config.amplitude * 0.35)
            let jitter = (rng.nextUnitDouble() * 2.0 - 1.0) * config.jitter
            let dist = (t - gustCenter) / gustWidth
            let gust = exp(-0.5 * dist * dist) * config.gustStrength
            raw[i] = config.baseIntensity + primary + harmonic + jitter + gust
        }

        // Light 3-tap smoothing so jitter feels aerodynamic instead of noisy
        var smoothed = raw
        if count >= 3 {
            for i in 1..<(count - 1) {
                smoothed[i] = raw[i - 1] * 0.2 + raw[i] * 0.6 + raw[i + 1] * 0.2
            }
        }

        let points = applyBounds(smoothed, lower: lower, upper: upper, mode: config.boundsMode)
        return NaturalWindCurve(points: points, totalSeconds: config.totalSeconds)
    }

    public static func applyBounds(
        _ values: [Double],
        lower: Int,
        upper: Int,
        mode: WindCurveBoundsMode
    ) -> [Int] {
        guard !values.isEmpty else { return [] }
        let lo = Double(max(0, min(100, lower)))
        let hi = Double(max(Int(lo), min(100, upper)))

        switch mode {
        case .clip:
            return values.map { Int(min(hi, max(lo, $0)).rounded()) }
        case .scale:
            guard let minVal = values.min(), let maxVal = values.max() else { return [] }
            if maxVal - minVal < 0.0001 {
                let clamped = Int(min(hi, max(lo, minVal)).rounded())
                return Array(repeating: clamped, count: values.count)
            }
            return values.map { v in
                let normalized = (v - minVal) / (maxVal - minVal)
                let scaled = lo + normalized * (hi - lo)
                return Int(min(hi, max(lo, scaled)).rounded())
            }
        }
    }

    /// Linearly interpolates between two finger touch indices so fast drags across the 128-point canvas never leave gaps.
    public static func interpolateStroke(
        in points: inout [Int],
        fromIndex: Int,
        fromValue: Int,
        toIndex: Int,
        toValue: Int,
        minValue: Int = 0,
        maxValue: Int = 100
    ) {
        guard !points.isEmpty else { return }
        let clampedFromIdx = max(0, min(points.count - 1, fromIndex))
        let clampedToIdx = max(0, min(points.count - 1, toIndex))
        let lo = max(0, min(100, minValue))
        let hi = max(lo, min(100, maxValue))
        let clampedFromVal = max(lo, min(hi, fromValue))
        let clampedToVal = max(lo, min(hi, toValue))

        if clampedFromIdx == clampedToIdx {
            points[clampedToIdx] = clampedToVal
            return
        }

        let startIdx = min(clampedFromIdx, clampedToIdx)
        let endIdx = max(clampedFromIdx, clampedToIdx)
        let startVal = clampedFromIdx < clampedToIdx ? clampedFromVal : clampedToVal
        let endVal = clampedFromIdx < clampedToIdx ? clampedToVal : clampedFromVal
        let span = Double(endIdx - startIdx)

        for idx in startIdx...endIdx {
            let progress = Double(idx - startIdx) / span
            let interpolated = Double(startVal) + (Double(endVal - startVal) * progress)
            points[idx] = max(lo, min(hi, Int(interpolated.rounded())))
        }
    }
}

private struct SeededGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func nextUInt64() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextUnitDouble() -> Double {
        Double(nextUInt64() >> 11) / Double(1 << 53)
    }
}
