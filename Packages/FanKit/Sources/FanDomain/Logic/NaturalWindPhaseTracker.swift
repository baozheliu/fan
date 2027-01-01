import Foundation

/// Tracks and phase-locks the fan hardware's true playback index within the 128-point natural wind curve
/// by matching consecutive observed `FFF3` speed readings against `curve.points`.
public struct NaturalWindPhaseTracker: Sendable, Equatable {
    private var history: [Int] = []
    private var lockedIndex: Int?
    private var lastMatchedAt: Date?

    public init() {}

    public mutating func reset() {
        history.removeAll(keepingCapacity: true)
        lockedIndex = nil
        lastMatchedAt = nil
    }

    /// Feeds a newly measured `FFF3` speed percentage and returns the phase-locked point index if confidently matched.
    @discardableResult
    public mutating func observe(
        measuredSpeed: Int,
        in points: [Int],
        totalSeconds: Int,
        at now: Date = Date()
    ) -> Int? {
        guard !points.isEmpty else {
            reset()
            return nil
        }

        let count = points.count
        let stepSec = max(0.5, Double(totalSeconds) / Double(count))

        // 1. If already locked, search forward neighborhood (exact match first, then ±1 tolerance)
        if let prevIdx = lockedIndex, let lastTime = lastMatchedAt {
            let elapsedSteps = max(0, Int((now.timeIntervalSince(lastTime) / stepSec).rounded()))
            let searchWindow = min(count - 1, max(4, elapsedSteps + 4))

            for delta in 0...searchWindow {
                let candidate = (prevIdx + delta) % count
                if points[candidate] == measuredSpeed {
                    lockedIndex = candidate
                    lastMatchedAt = now
                    appendHistory(measuredSpeed)
                    return candidate
                }
            }
            for delta in 0...searchWindow {
                let candidate = (prevIdx + delta) % count
                if abs(points[candidate] - measuredSpeed) <= 1 {
                    lockedIndex = candidate
                    lastMatchedAt = now
                    appendHistory(measuredSpeed)
                    return candidate
                }
            }
        }

        appendHistory(measuredSpeed)

        // 2. Global exact match for the latest sample: if unique in the entire 128-point curve, lock immediately!
        let exactSingleMatches = (0..<count).filter { points[$0] == measuredSpeed }
        if exactSingleMatches.count == 1, let unique = exactSingleMatches.first {
            lockedIndex = unique
            lastMatchedAt = now
            return unique
        }

        // 3. Multi-sample sequence match using the last 2..4 observed speeds
        let matchingWindow = min(4, history.count)
        guard matchingWindow >= 2 else { return lockedIndex }

        var bestIndex: Int?
        var bestScore = Int.max
        var exactSeqMatches: [Int] = []

        for endIdx in 0..<count where points[endIdx] == measuredSpeed {
            var score = 0
            var allExact = true
            for back in 1..<matchingWindow {
                let histVal = history[history.count - 1 - back]
                // Allow 0..2 step advance per poll interval
                let d0 = abs(points[(endIdx - back + count) % count] - histVal)
                let d1 = abs(points[(endIdx - back - 1 + count) % count] - histVal)
                let d = min(d0, d1)
                score += d
                if d > 0 { allExact = false }
            }
            if allExact {
                exactSeqMatches.append(endIdx)
            }
            if score < bestScore {
                bestScore = score
                bestIndex = endIdx
            }
        }

        if exactSeqMatches.count == 1, let unique = exactSeqMatches.first {
            lockedIndex = unique
            lastMatchedAt = now
            return unique
        }
        if bestScore <= matchingWindow, let idx = bestIndex {
            lockedIndex = idx
            lastMatchedAt = now
            return idx
        }

        return lockedIndex
    }

    public var currentLockedIndex: Int? {
        lockedIndex
    }

    private mutating func appendHistory(_ value: Int) {
        if history.last == value && history.count >= 2 && history[history.count - 2] == value {
            return
        }
        history.append(value)
        if history.count > 6 {
            history.removeFirst(history.count - 6)
        }
    }
}
