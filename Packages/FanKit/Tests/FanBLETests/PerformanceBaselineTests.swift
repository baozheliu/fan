import FanBLE
import FanDomain
import FanFeatures
import Foundation
import Testing

/// Empirical performance benchmark calibrated to real measured W96D V2.0 BLE RTTs
/// (70ms per GATT read/write, captured from iPhone 17 Pro ble_trace.log).
@Suite("Performance Empirical Benchmark")
struct PerformanceBaselineTests {
    @Test("Capture empirical BEFORE/AFTER metrics: connect, post-connect tap, mid-poll switch, UI optimistic latency, FFF3 sync")
    func measureEmpiricalPerformanceMetrics() async throws {
        // Real measured W96D V2.0 RTT = 70ms; curve changes every 1.0s (accelerated 2x for fast test)
        let mock = MockBLETransport(configuration: .init(
            simulatedLatency: .milliseconds(70),
            natureWindStepInterval: .milliseconds(1000)
        ))
        let client = FanBLEClient(transport: mock, mutexSwitchDelay: .milliseconds(50), speedCoalesceWindow: .milliseconds(80))
        let dev = DiscoveredFanDevice(id: MockBLETransport.defaultVirtualDeviceId, name: "W96D_100001", rssi: -52, isSimulated: true)

        // 1. Connect -> Ready latency
        let connectStart = ContinuousClock.now
        try await client.connect(to: dev)
        let connectReadyMs = connectStart.duration(to: .now).asMilliseconds

        // 2. First button tap right after connect (measures deferredSync head-of-line blocking)
        try? await Task.sleep(for: .milliseconds(30))
        let postConnectTapStart = ContinuousClock.now
        try await client.setGear(3)
        let postConnectTapMs = postConnectTapStart.duration(to: .now).asMilliseconds

        // 3. Measure FanAppStore UI feedback latency on switch toggle (time until store.snapshot reflects toggle)
        let store = await MainActor.run {
            FanAppStore(
                liveClient: client,
                simulatedClient: client,
                curveRepository: NullCurveRepo(),
                preferencesStore: NullPrefsStore()
            )
        }
        try? await Task.sleep(for: .milliseconds(50))

        // Write a strictly ascending curve [10, 15, 20, 25, ...] so every step produces a distinct FFF3 value
        let stairCurve = NaturalWindCurve(points: (0..<128).map { min(100, 10 + ($0 % 18) * 5) }, totalSeconds: 128)
        try await client.writeNaturalWindCurve(stairCurve, persistToFlash: false)

        let uiToggleStart = ContinuousClock.now
        let uiToggleTask = Task { @MainActor in
            await store.setNaturalWind(true)
        }
        // Poll UI state every 2ms to measure actual UI visible feedback latency
        var uiFeedbackMs: Double = -1
        for _ in 0..<1500 {
            let isOn = await MainActor.run { store.snapshot.isNaturalWindOn }
            if isOn {
                uiFeedbackMs = uiToggleStart.duration(to: .now).asMilliseconds
                break
            }
            try? await Task.sleep(for: .milliseconds(2))
        }
        await uiToggleTask.value
        let fullSwitchRoundTripMs = uiToggleStart.duration(to: .now).asMilliseconds

        // 4. Measure FFF3 sampling cadence and capture rate over a 5.0-second natural wind window (5 hardware steps)
        let stats = StreamStatsRecorder()
        let observerTask = Task {
            for await snap in client.snapshots {
                if Task.isCancelled { break }
                await stats.record(snap)
            }
        }

        // Trigger a mid-poll switch tap during active polling to measure worst-case queue blocking
        try? await Task.sleep(for: .milliseconds(1600))
        let midPollSwitchStart = ContinuousClock.now
        try await client.setLight(false)
        let midPollSwitchMs = midPollSwitchStart.duration(to: .now).asMilliseconds

        try? await Task.sleep(for: .milliseconds(3400))
        observerTask.cancel()

        let result = await stats.summary()

        print("PERF_METRIC connect_ready_ms=\(String(format: "%.1f", connectReadyMs))")
        print("PERF_METRIC post_connect_first_tap_ms=\(String(format: "%.1f", postConnectTapMs))")
        print("PERF_METRIC ui_switch_visual_feedback_ms=\(String(format: "%.1f", uiFeedbackMs))")
        print("PERF_METRIC switch_ble_roundtrip_ms=\(String(format: "%.1f", fullSwitchRoundTripMs))")
        print("PERF_METRIC mid_poll_switch_ms=\(String(format: "%.1f", midPollSwitchMs))")
        print("PERF_METRIC fff3_distinct_steps_captured=\(result.speedChangeCount)/5 avg_gap_ms=\(String(format: "%.1f", result.avgGapMs)) max_gap_ms=\(String(format: "%.1f", result.maxGapMs))")

        await client.disconnect(userInitiated: true)
        #expect(connectReadyMs > 0)
    }
}

private actor StreamStatsRecorder {
    private var lastSpeed = -1
    private var speedTimestamps: [ContinuousClock.Instant] = []

    func record(_ snap: FanSnapshot) {
        if snap.isNaturalWindOn && snap.speedPercent != lastSpeed {
            lastSpeed = snap.speedPercent
            speedTimestamps.append(.now)
        }
    }

    func summary() -> (speedChangeCount: Int, avgGapMs: Double, maxGapMs: Double) {
        var gaps: [Double] = []
        if speedTimestamps.count >= 2 {
            for i in 1..<speedTimestamps.count {
                gaps.append(speedTimestamps[i - 1].duration(to: speedTimestamps[i]).asMilliseconds)
            }
        }
        let avg = gaps.isEmpty ? -1 : gaps.reduce(0, +) / Double(gaps.count)
        let mx = gaps.max() ?? -1
        return (speedTimestamps.count, avg, mx)
    }
}

private struct NullCurveRepo: CurveRepositoryProtocol {
    func fetchAll() async throws -> [SavedWindCurve] { [] }
    func save(_ curve: SavedWindCurve) async throws {}
    func delete(id: UUID) async throws {}
}

private final class NullPrefsStore: PreferencesStoreProtocol, @unchecked Sendable {
    func loadDashboardMetrics() -> [DashboardMetricKind] { DashboardMetricKind.defaultSelection }
    func saveDashboardMetrics(_ metrics: [DashboardMetricKind]) {}
    func loadLastConnectedDeviceId() -> UUID? { nil }
    func saveLastConnectedDeviceId(_ id: UUID?) {}
    func loadLastConnectedDeviceName() -> String? { nil }
    func saveLastConnectedDeviceName(_ name: String?) {}
}

private extension Duration {
    var asMilliseconds: Double {
        let c = components
        return Double(c.seconds) * 1000.0 + Double(c.attoseconds) / 1e15
    }
}
