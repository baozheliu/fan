import FanDesignSystem
import FanDomain
import Foundation
import Observation
import SwiftUI

/// Central `@MainActor` observable store coordinating all feature tabs with the active `FanDeviceClient`.
@Observable
@MainActor
public final class FanAppStore {
    public enum AppTab: Int, CaseIterable, Hashable, Sendable {
        case control = 0
        case naturalWind = 1
        case power = 2
        case settings = 3

        public var title: String {
            switch self {
            case .control: "风力"
            case .naturalWind: "自然风"
            case .power: "电量"
            case .settings: "设置"
            }
        }

        public var iconName: String {
            switch self {
            case .control: "fan"
            case .naturalWind: "wind"
            case .power: "battery.75percent"
            case .settings: "slider.horizontal.3"
            }
        }
    }

    // Navigation & global overlays
    public var selectedTab: AppTab = .control
    public var isScannerPresented = false
    public var activeToast: FanToast?

    // Live device state
    public private(set) var snapshot = FanSnapshot()
    public private(set) var connectionState: ConnectionState = .disconnected
    public private(set) var adapterState: BluetoothAdapterState = .unknown
    public private(set) var discoveredDevices: [DiscoveredFanDevice] = []
    public private(set) var traces: [BLETraceEntry] = []
    public private(set) var characteristicDumps: [CharacteristicDump] = []
    public private(set) var isDumpingCharacteristics = false
    public private(set) var isBusy = false
    public private(set) var isUsingSimulatedClient = false

    // User preferences
    public var selectedMetrics: [DashboardMetricKind]
    public var activeControlTiles: [ControlTileKind]
    public private(set) var lastConnectedDeviceId: UUID?
    public private(set) var lastConnectedDeviceName: String?

    // Natural wind isolated draft state (never clobbered by background polling)
    public var draftCurve: NaturalWindCurve = .defaultBalanced
    public var hasUnsavedCurveChanges = false
    public private(set) var isSyncingCurveRealtime = false
    public private(set) var lockedNaturalWindIndex: Int?
    public var curveGeneratorConfig: WindCurveGeneratorConfig = WindCurvePresetStyle.balanced.defaultConfig
    public private(set) var savedCurves: [SavedWindCurve] = []
    private var curveUndoStack: [NaturalWindCurve] = []

    public var canUndoCurveEdit: Bool { !curveUndoStack.isEmpty }

    // Speed calibration isolated draft
    public var draftSpeedCalibration: [Int] = [25, 40, 60, 100]
    public var hasUnsavedCalibrationChanges = false
    public private(set) var isSyncingCalibration = false

    // Optimistic UI guard windows (prevents stale in-flight polls from snapping switches/sliders back)
    private var speedGuardUntil: Date = .distantPast
    private var controlGuardUntil: Date = .distantPast
    private var settingsGuardUntil: Date = .distantPast
    private var phaseTracker = NaturalWindPhaseTracker()

    private let liveClient: any FanDeviceClient
    private let simulatedClient: any FanDeviceClient
    private var activeClient: any FanDeviceClient
    private let curveRepository: any CurveRepositoryProtocol
    private let preferencesStore: any PreferencesStoreProtocol

    private var streamTasks: [Task<Void, Never>] = []
    private var traceStreamTask: Task<Void, Never>?
    private var connectTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var realtimeCurveSyncTask: Task<Void, Never>?
    private var flashPersistCurveTask: Task<Void, Never>?
    private var calibrationAutoSaveTask: Task<Void, Never>?

    public init(
        liveClient: any FanDeviceClient,
        simulatedClient: any FanDeviceClient,
        curveRepository: any CurveRepositoryProtocol,
        preferencesStore: any PreferencesStoreProtocol
    ) {
        self.liveClient = liveClient
        self.simulatedClient = simulatedClient
        self.activeClient = liveClient
        self.curveRepository = curveRepository
        self.preferencesStore = preferencesStore

        self.selectedMetrics = preferencesStore.loadDashboardMetrics()
        self.activeControlTiles = preferencesStore.loadControlTiles()
        self.lastConnectedDeviceId = preferencesStore.loadLastConnectedDeviceId()
        self.lastConnectedDeviceName = preferencesStore.loadLastConnectedDeviceName()

        bindStreams(to: activeClient)
        Task { await loadSavedCurves() }
    }

    // MARK: - Client Switching & Connection

    public func switchToSimulatedModeAndConnect() async {
        await disconnect(userInitiated: true)
        isUsingSimulatedClient = true
        activeClient = simulatedClient
        bindStreams(to: simulatedClient)

        do {
            try await simulatedClient.startScanning()
            try? await Task.sleep(for: .milliseconds(60))
            let virtual = DiscoveredFanDevice(
                id: UUID(uuidString: "66FD0BE2-FC99-B875-0E57-A93BE7AFDD43")!,
                name: "W96D (虚拟演示)",
                rssi: -52,
                isSimulated: true
            )
            try await connect(to: virtual)
            isScannerPresented = false
        } catch {
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func switchToLiveBluetoothMode() async {
        guard isUsingSimulatedClient else { return }
        await disconnect(userInitiated: true)
        isUsingSimulatedClient = false
        activeClient = liveClient
        bindStreams(to: liveClient)
    }

    public func startScanning() async {
        if isUsingSimulatedClient {
            await switchToLiveBluetoothMode()
        }
        do {
            try await activeClient.startScanning()
        } catch {
            showToast(error.localizedDescription, style: .warning)
        }
    }

    public func stopScanning() async {
        await activeClient.stopScanning()
    }

    /// Non-blocking connect entry: immediately transitions UI into `.connecting` state so the scanner sheet
    /// can dismiss smoothly at 0ms while the BLE handshake progresses in the background.
    public func beginConnect(to device: DiscoveredFanDevice) {
        connectTask?.cancel()
        connectionState = .connecting(deviceName: device.name, stage: "正在建立蓝牙连接…")
        connectTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.connect(to: device)
            } catch {
                if !Task.isCancelled {
                    FanHaptics.notify(.error)
                    self.showToast("连接失败：\(error.localizedDescription)", style: .error)
                }
            }
        }
    }

    public func cancelConnecting() {
        connectTask?.cancel()
        connectTask = nil
        Task { await disconnect(userInitiated: true) }
    }

    public func connect(to device: DiscoveredFanDevice) async throws {
        isBusy = true
        defer { isBusy = false }
        try await activeClient.connect(to: device)
        if !device.isSimulated {
            lastConnectedDeviceId = device.id
            lastConnectedDeviceName = device.name
            preferencesStore.saveLastConnectedDeviceId(device.id)
            preferencesStore.saveLastConnectedDeviceName(device.name)
        }
        FanHaptics.notify(.success)
    }

    public func reconnectLastDevice() async {
        guard let id = lastConnectedDeviceId else {
            isScannerPresented = true
            return
        }
        if isUsingSimulatedClient {
            await switchToLiveBluetoothMode()
        }
        isBusy = true
        defer { isBusy = false }
        do {
            try await activeClient.reconnectLastDevice(id: id)
            FanHaptics.notify(.success)
        } catch {
            showToast("自动重连失败，请手动扫描", style: .warning)
            isScannerPresented = true
        }
    }

    public func disconnect(userInitiated: Bool = true) async {
        realtimeCurveSyncTask?.cancel()
        flashPersistCurveTask?.cancel()
        calibrationAutoSaveTask?.cancel()
        await activeClient.disconnect(userInitiated: userInitiated)
        characteristicDumps = []
        hasUnsavedCurveChanges = false
        isSyncingCurveRealtime = false
        isSyncingCalibration = false
        lockedNaturalWindIndex = nil
        phaseTracker.reset()
        hasUnsavedCalibrationChanges = false
    }

    public func setSceneActive(_ active: Bool) async {
        await activeClient.setPollingPaused(!active)
    }

    // MARK: - Control Actions

    public func refreshAll() async {
        do {
            try await activeClient.refreshAll()
        } catch {
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setGear(_ gear: Int) async {
        FanHaptics.impact(.medium)
        let prev = (snapshot.gear, snapshot.speedPercent, snapshot.isNaturalWindOn, snapshot.isTurboOn)
        speedGuardUntil = Date().addingTimeInterval(0.65)
        controlGuardUntil = Date().addingTimeInterval(0.65)

        // Instant 0ms optimistic UI update
        snapshot.gear = gear
        snapshot.isNaturalWindOn = false
        snapshot.isTurboOn = false
        if gear == 0 {
            snapshot.speedPercent = 0
        } else if gear <= snapshot.speedCalibration.count {
            snapshot.speedPercent = snapshot.speedCalibration[gear - 1]
        }

        do {
            try await activeClient.setGear(gear)
        } catch {
            // Rollback on hardware write error
            snapshot.gear = prev.0
            snapshot.speedPercent = prev.1
            snapshot.isNaturalWindOn = prev.2
            snapshot.isTurboOn = prev.3
            FanHaptics.notify(.error)
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setSpeed(_ percent: Int, commitImmediately: Bool) async {
        speedGuardUntil = Date().addingTimeInterval(commitImmediately ? 0.55 : 0.7)
        controlGuardUntil = Date().addingTimeInterval(0.55)
        snapshot.speedPercent = percent
        if percent == 0 { snapshot.gear = 0 }
        do {
            try await activeClient.setSpeed(percent, commitImmediately: commitImmediately)
        } catch {
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setNaturalWind(_ enabled: Bool) async {
        FanHaptics.selection()
        let prev = (snapshot.isNaturalWindOn, snapshot.isTurboOn, snapshot.gear)
        controlGuardUntil = Date().addingTimeInterval(0.75)

        // Instant 0ms optimistic UI update
        snapshot.isNaturalWindOn = enabled
        if enabled {
            snapshot.isTurboOn = false
            if snapshot.gear == 0 { snapshot.gear = 1 }
            phaseTracker.reset()
        } else {
            phaseTracker.reset()
            lockedNaturalWindIndex = nil
        }

        do {
            try await activeClient.setNaturalWind(enabled)
        } catch {
            snapshot.isNaturalWindOn = prev.0
            snapshot.isTurboOn = prev.1
            snapshot.gear = prev.2
            FanHaptics.notify(.error)
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setTurbo(_ enabled: Bool) async {
        FanHaptics.impact(.rigid)
        let prev = (snapshot.isTurboOn, snapshot.isNaturalWindOn, snapshot.gear)
        controlGuardUntil = Date().addingTimeInterval(0.75)

        snapshot.isTurboOn = enabled
        if enabled {
            snapshot.isNaturalWindOn = false
            if snapshot.gear == 0 { snapshot.gear = 1 }
        }

        do {
            try await activeClient.setTurbo(enabled)
        } catch {
            snapshot.isTurboOn = prev.0
            snapshot.isNaturalWindOn = prev.1
            snapshot.gear = prev.2
            FanHaptics.notify(.error)
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setTurboDuration(_ seconds: Int) async {
        let prev = snapshot.turboDurationSeconds
        controlGuardUntil = Date().addingTimeInterval(0.65)
        snapshot.turboDurationSeconds = seconds == 0 ? 199 : seconds
        do {
            try await activeClient.setTurboDuration(seconds)
        } catch {
            snapshot.turboDurationSeconds = prev
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setTimerSeconds(_ seconds: Int) async {
        let prev = snapshot.timerRemainingSeconds
        controlGuardUntil = Date().addingTimeInterval(0.65)
        snapshot.timerRemainingSeconds = seconds
        do {
            try await activeClient.setTimerSeconds(seconds)
        } catch {
            snapshot.timerRemainingSeconds = prev
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setLight(_ on: Bool) async {
        FanHaptics.selection()
        let prev = snapshot.isLightOn
        controlGuardUntil = Date().addingTimeInterval(0.7)
        snapshot.isLightOn = on
        do {
            try await activeClient.setLight(on)
        } catch {
            snapshot.isLightOn = prev
            showToast(error.localizedDescription, style: .error)
        }
    }

    // MARK: - Settings Actions

    public func setShutdownDelay(_ seconds: Int) async {
        let prev = snapshot.shutdownDelaySeconds
        settingsGuardUntil = Date().addingTimeInterval(0.85)
        let normalized = seconds == 0 ? 0 : max(10, seconds)
        snapshot.shutdownDelaySeconds = normalized
        do {
            try await activeClient.setShutdownDelay(normalized)
        } catch {
            snapshot.shutdownDelaySeconds = prev
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setGearDownMode(_ mode: GearDownMode) async {
        FanHaptics.selection()
        let prev = snapshot.gearDownMode
        settingsGuardUntil = Date().addingTimeInterval(0.7)
        snapshot.gearDownMode = mode
        do {
            try await activeClient.setGearDownMode(mode)
        } catch {
            snapshot.gearDownMode = prev
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setEcoMode(_ enabled: Bool) async {
        FanHaptics.selection()
        let prev = snapshot.isEcoModeOn
        settingsGuardUntil = Date().addingTimeInterval(0.75)
        snapshot.isEcoModeOn = enabled
        do {
            try await activeClient.setEcoMode(enabled)
        } catch {
            snapshot.isEcoModeOn = prev
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func setBleSnBroadcast(_ enabled: Bool) async {
        FanHaptics.selection()
        let prev = snapshot.isBleSnBroadcastOn
        settingsGuardUntil = Date().addingTimeInterval(0.75)
        snapshot.isBleSnBroadcastOn = enabled
        do {
            try await activeClient.setBleSnBroadcast(enabled)
        } catch {
            snapshot.isBleSnBroadcastOn = prev
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func updateDraftCalibration(gearIndex: Int, value: Int) {
        guard draftSpeedCalibration.indices.contains(gearIndex) else { return }
        draftSpeedCalibration[gearIndex] = min(100, max(1, value))
        hasUnsavedCalibrationChanges = draftSpeedCalibration != snapshot.speedCalibration
    }

    public func updateDraftCalibrationAll(_ speeds: [Int]) {
        guard speeds.count == 4 else { return }
        draftSpeedCalibration = speeds.map { min(100, max(1, $0)) }
        hasUnsavedCalibrationChanges = draftSpeedCalibration != snapshot.speedCalibration
    }

    /// Live-auditions a specific calibration gear (`1...4`) while dragging in Settings,
    /// keeping `snapshot.gear` and `snapshot.speedPercent` synchronized with the physical fan.
    public func auditionCalibrationGear(_ gear: Int, speed: Int) async {
        let clampedGear = min(4, max(1, gear))
        let clampedSpeed = min(100, max(1, speed))
        speedGuardUntil = Date().addingTimeInterval(0.8)
        controlGuardUntil = Date().addingTimeInterval(0.8)
        snapshot.isNaturalWindOn = false
        snapshot.isTurboOn = false
        snapshot.gear = clampedGear
        snapshot.speedPercent = clampedSpeed
        do {
            try await activeClient.setSpeed(clampedSpeed, commitImmediately: false)
        } catch {
            showToast(error.localizedDescription, style: .error)
        }
    }

    /// Automatically persists calibrated 4-gear speeds silently on gesture release or reset,
    /// and synchronizes the hardware gear register (`FFF1`) so Home & Settings stay locked in sync.
    public func commitSpeedCalibrationAutomatically(_ speeds: [Int], auditionedGear: Int? = nil) {
        let previousCalib = snapshot.speedCalibration
        let previousMatchedGear = snapshot.matchedActiveGear
        updateDraftCalibrationAll(speeds)
        guard connectionState.isConnected else { return }
        let target = draftSpeedCalibration

        // Decide which gear should be synced onto hardware after FFF7 writes:
        // 1. If user live-auditioned a specific gear (1...4), lock hardware onto that gear at its new speed.
        // 2. Otherwise (muted edit / reset), only refresh hardware if the currently running gear's speed changed.
        let gearToSync: Int? = {
            if let g = auditionedGear, (1...4).contains(g) {
                return g
            }
            if let runningGear = previousMatchedGear, (1...4).contains(runningGear),
               previousCalib.count == 4, previousCalib[runningGear - 1] != target[runningGear - 1]
            {
                return runningGear
            }
            return nil
        }()

        // Immediate optimistic state update so switching back to Home tab shows exact alignment right away
        snapshot.speedCalibration = target
        if let g = gearToSync {
            controlGuardUntil = Date().addingTimeInterval(1.0)
            speedGuardUntil = Date().addingTimeInterval(1.0)
            snapshot.isNaturalWindOn = false
            snapshot.isTurboOn = false
            snapshot.gear = g
            snapshot.speedPercent = target[g - 1]
        }

        calibrationAutoSaveTask?.cancel()
        calibrationAutoSaveTask = Task { [weak self] in
            guard let self else { return }
            self.isSyncingCalibration = true
            defer { self.isSyncingCalibration = false }
            do {
                try await self.activeClient.setSpeedCalibration(target, ecoMode: nil)
                if let g = gearToSync {
                    try await self.activeClient.setGear(g)
                }
                if self.draftSpeedCalibration == target {
                    self.hasUnsavedCalibrationChanges = false
                }
            } catch {
                if !Task.isCancelled {
                    FanHaptics.notify(.error)
                    self.showToast(error.localizedDescription, style: .error)
                }
            }
        }
    }

    public func saveSpeedCalibration() async {
        do {
            try await activeClient.setSpeedCalibration(draftSpeedCalibration, ecoMode: nil)
            hasUnsavedCalibrationChanges = false
        } catch {
            FanHaptics.notify(.error)
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func resetDraftCalibrationToDefaults() {
        draftSpeedCalibration = snapshot.isCompatMode ? [30, 50, 70, 100] : [25, 40, 60, 100]
        hasUnsavedCalibrationChanges = draftSpeedCalibration != snapshot.speedCalibration
    }

    public func resetCalibrationToDefaultsAndSave() {
        let defaults = snapshot.isCompatMode ? [30, 50, 70, 100] : [25, 40, 60, 100]
        commitSpeedCalibrationAutomatically(defaults)
    }

    // MARK: - Power & Battery

    public func setBatteryCapacityMwh(_ mwh: Int) async {
        do {
            try await activeClient.setBatteryCapacityMwh(mwh)
            FanHaptics.notify(.success)
            showToast("电池容量已更新为 \(mwh) mWh", style: .success)
        } catch {
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func clearBatteryStats() async {
        do {
            try await activeClient.clearBatteryStats()
            showToast("已重新开始统计电量", style: .success)
        } catch {
            showToast(error.localizedDescription, style: .error)
        }
    }

    // MARK: - Home Control Tile Customization

    public func isControlTileSupported(_ tile: ControlTileKind) -> Bool {
        let cap = snapshot.capabilities
        switch tile {
        case .naturalWind: return cap.supportsNaturalWind
        case .turbo: return cap.supportsTurbo
        case .timer: return cap.supportsTimer
        case .light: return cap.supportsLight
        case .ecoMode: return cap.supportsEcoMode
        case .alwaysOnBluetooth, .gearDownMode, .batteryOverview, .livePower: return true
        }
    }

    public var visibleControlTiles: [ControlTileKind] {
        activeControlTiles.filter { isControlTileSupported($0) }
    }

    public var availableControlTilesToAdd: [ControlTileKind] {
        ControlTileKind.allCases.filter { tile in
            isControlTileSupported(tile) && !activeControlTiles.contains(tile)
        }
    }

    public func addControlTile(_ tile: ControlTileKind) {
        guard !activeControlTiles.contains(tile) else { return }
        activeControlTiles.append(tile)
        preferencesStore.saveControlTiles(activeControlTiles)
        FanHaptics.selection()
    }

    public func removeControlTile(_ tile: ControlTileKind) {
        activeControlTiles.removeAll { $0 == tile }
        preferencesStore.saveControlTiles(activeControlTiles)
        FanHaptics.selection()
    }

    public func moveControlTiles(from source: IndexSet, to destination: Int) {
        activeControlTiles.move(fromOffsets: source, toOffset: destination)
        preferencesStore.saveControlTiles(activeControlTiles)
        FanHaptics.selection()
    }

    public func resetControlTilesToDefault() {
        activeControlTiles = ControlTileKind.defaultOrder
        preferencesStore.saveControlTiles(activeControlTiles)
        FanHaptics.selection()
    }

    // MARK: - Dashboard Metric Customization

    public func toggleDashboardMetric(_ kind: DashboardMetricKind) {
        if let idx = selectedMetrics.firstIndex(of: kind) {
            selectedMetrics.remove(at: idx)
            preferencesStore.saveDashboardMetrics(selectedMetrics)
            FanHaptics.selection()
        } else {
            if selectedMetrics.count >= 4 {
                FanHaptics.notify(.warning)
                showToast("已满 4 项，请先取消选中一个数据项", style: .warning)
                return
            }
            selectedMetrics.append(kind)
            preferencesStore.saveDashboardMetrics(selectedMetrics)
            FanHaptics.selection()
        }
    }

    // MARK: - Natural Wind Draft & Library

    /// When always-on Bluetooth (`FFF5 == 0`) is disabled, enforce a 1% minimum curve floor
    /// so natural wind never drops to 0% and triggers hardware auto-shutdown / BLE disconnect.
    public var minimumAllowedCurveBound: Int {
        snapshot.shutdownDelaySeconds == 0 ? 0 : 1
    }

    public var isAlwaysOnBluetoothEnabled: Bool {
        snapshot.shutdownDelaySeconds == 0
    }

    private func pushCurveUndoSnapshot() {
        if curveUndoStack.last != draftCurve {
            curveUndoStack.append(draftCurve)
            if curveUndoStack.count > 16 {
                curveUndoStack.removeFirst()
            }
        }
    }

    public func undoLastCurveEdit() {
        guard let previous = curveUndoStack.popLast() else { return }
        FanHaptics.selection()
        draftCurve = previous
        hasUnsavedCurveChanges = true
        phaseTracker.reset()
        lockedNaturalWindIndex = nil
        scheduleRealtimeCurveSync(delay: .milliseconds(60))
    }

    /// Applies a gentle cyclic smoothing pass to polish freehand strokes into a natural breeze.
    public func smoothDraftCurve() {
        let src = draftCurve.points
        guard src.count >= 4 else { return }
        pushCurveUndoSnapshot()
        let floor = minimumAllowedCurveBound
        let ceiling = max(floor, curveGeneratorConfig.upperBound)
        let n = src.count
        var smoothed = src
        for i in 0..<n {
            let prev = src[(i - 1 + n) % n]
            let curr = src[i]
            let next = src[(i + 1) % n]
            let avg = Int((Double(prev) * 0.25 + Double(curr) * 0.50 + Double(next) * 0.25).rounded())
            smoothed[i] = max(floor, min(ceiling, avg))
        }
        FanHaptics.selection()
        draftCurve = NaturalWindCurve(points: smoothed, totalSeconds: draftCurve.totalSeconds)
        hasUnsavedCurveChanges = true
        phaseTracker.reset()
        lockedNaturalWindIndex = nil
        scheduleRealtimeCurveSync(delay: .milliseconds(80))
    }

    public func applyHandDrawnPoints(_ points: [Int]) {
        realtimeCurveSyncTask?.cancel()
        flashPersistCurveTask?.cancel()
        pushCurveUndoSnapshot()
        let floor = minimumAllowedCurveBound
        let safePoints = points.map { max(floor, min(100, $0)) }
        draftCurve = NaturalWindCurve(points: safePoints, totalSeconds: draftCurve.totalSeconds)
        hasUnsavedCurveChanges = true
        phaseTracker.reset()
        lockedNaturalWindIndex = nil
        scheduleRealtimeCurveSync(delay: .milliseconds(60))
    }

    /// Fast 60fps local preview while scrubbing graphical wind controls (zero BLE traffic until finger lift).
    public func previewCurveFromConfig() {
        let floor = minimumAllowedCurveBound
        if curveGeneratorConfig.lowerBound < floor {
            curveGeneratorConfig.lowerBound = floor
        }
        curveGeneratorConfig.style = .custom
        draftCurve = CurveGenerator.generate(config: curveGeneratorConfig, seed: 2026)
        hasUnsavedCurveChanges = true
    }

    public func regenerateCurveFromConfig() {
        FanHaptics.selection()
        pushCurveUndoSnapshot()
        let floor = minimumAllowedCurveBound
        if curveGeneratorConfig.lowerBound < floor {
            curveGeneratorConfig.lowerBound = floor
        }
        draftCurve = CurveGenerator.generate(config: curveGeneratorConfig)
        hasUnsavedCurveChanges = true
        phaseTracker.reset()
        lockedNaturalWindIndex = nil
        scheduleRealtimeCurveSync(delay: .milliseconds(150))
    }

    private func scheduleRealtimeCurveSync(delay: Duration) {
        guard connectionState.isConnected, snapshot.capabilities.supportsWriteCurve else { return }
        realtimeCurveSyncTask?.cancel()
        flashPersistCurveTask?.cancel()

        let targetCurve = draftCurve
        realtimeCurveSyncTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled, let self else { return }
            self.isSyncingCurveRealtime = true
            do {
                try await self.activeClient.writeNaturalWindCurve(targetCurve, persistToFlash: false)
                guard !Task.isCancelled else { return }
                self.isSyncingCurveRealtime = false
                if self.draftCurve.points == targetCurve.points {
                    self.hasUnsavedCurveChanges = false
                }
                self.scheduleQuietFlashPersist(for: targetCurve)
            } catch {
                self.isSyncingCurveRealtime = false
                if !Task.isCancelled {
                    self.showToast("实时同步曲线失败：\(error.localizedDescription)", style: .error)
                }
            }
        }
    }

    private func scheduleQuietFlashPersist(for curve: NaturalWindCurve) {
        flashPersistCurveTask?.cancel()
        flashPersistCurveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            guard self.connectionState.isConnected, self.draftCurve.points == curve.points else { return }
            // Lightweight 1-byte FFE4=0x01 Flash commit without re-sending 128 bytes
            try? await self.activeClient.persistNaturalWindCurveToFlash()
        }
    }

    public func applyPresetStyle(_ style: WindCurvePresetStyle) {
        let currentBounds = (curveGeneratorConfig.lowerBound, curveGeneratorConfig.upperBound, curveGeneratorConfig.boundsMode)
        var next = style.defaultConfig
        next.lowerBound = currentBounds.0
        next.upperBound = currentBounds.1
        next.boundsMode = currentBounds.2
        curveGeneratorConfig = next
        if style != .custom {
            regenerateCurveFromConfig()
        }
    }

    /// Writes unsaved curve edits to the fan (if any) and starts natural wind testing in one tap.
    public func writeCurveAndToggleNaturalWindTest() async {
        if snapshot.isNaturalWindOn {
            await setNaturalWind(false)
            return
        }
        if hasUnsavedCurveChanges {
            isBusy = true
            do {
                try await activeClient.writeNaturalWindCurve(draftCurve, persistToFlash: true)
                hasUnsavedCurveChanges = false
                isBusy = false
            } catch {
                isBusy = false
                FanHaptics.notify(.error)
                showToast("写入曲线失败：\(error.localizedDescription)", style: .error)
                return
            }
        }
        await setNaturalWind(true)
    }

    public func writeDraftCurveToDevice() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await activeClient.writeNaturalWindCurve(draftCurve, persistToFlash: true)
            hasUnsavedCurveChanges = false
            FanHaptics.notify(.success)
        } catch {
            FanHaptics.notify(.error)
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func restoreCurveFromDevice() async {
        guard connectionState.isConnected else {
            if let existing = snapshot.deviceCurve {
                draftCurve = existing
                hasUnsavedCurveChanges = false
            }
            return
        }
        do {
            let curve = try await activeClient.readNaturalWindCurve()
            draftCurve = curve
            hasUnsavedCurveChanges = false
            FanHaptics.selection()
        } catch {
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func restoreDefaultCurveOnDevice() async {
        if connectionState.isConnected {
            do {
                let curve = try await activeClient.restoreDefaultNaturalWindCurve()
                draftCurve = curve
                hasUnsavedCurveChanges = false
                FanHaptics.selection()
                return
            } catch {
                showToast(error.localizedDescription, style: .error)
            }
        } else {
            draftCurve = .defaultBalanced
            hasUnsavedCurveChanges = false
            FanHaptics.selection()
        }
    }

    public func loadSavedCurves() async {
        do {
            savedCurves = try await curveRepository.fetchAll()
        } catch {
            showToast("加载曲线库失败：\(error.localizedDescription)", style: .error)
        }
    }

    public func saveCurrentCurveToLibrary(name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "自然风 \(savedCurves.count + 1)" : trimmed
        let record = SavedWindCurve(
            name: finalName,
            points: draftCurve.points,
            totalSeconds: draftCurve.totalSeconds
        )
        do {
            try await curveRepository.save(record)
            await loadSavedCurves()
            FanHaptics.notify(.success)
            showToast("已收藏到我的曲线", style: .success)
        } catch {
            showToast("收藏失败：\(error.localizedDescription)", style: .error)
        }
    }

    public func deleteSavedCurve(id: UUID) async {
        do {
            try await curveRepository.delete(id: id)
            await loadSavedCurves()
        } catch {
            showToast("删除失败：\(error.localizedDescription)", style: .error)
        }
    }

    public func loadCurveFromLibrary(_ saved: SavedWindCurve) {
        let floor = minimumAllowedCurveBound
        let safePoints = saved.points.map { max(floor, min(100, $0)) }
        draftCurve = NaturalWindCurve(points: safePoints, totalSeconds: saved.totalSeconds)
        hasUnsavedCurveChanges = true
        phaseTracker.reset()
        lockedNaturalWindIndex = nil
        FanHaptics.selection()
        if connectionState.isConnected {
            scheduleRealtimeCurveSync(delay: .zero)
        }
    }

    public func exportDraftCurveJSON() -> String {
        let dto = SavedWindCurve(name: "WITRN 自然风曲线", points: draftCurve.points, totalSeconds: draftCurve.totalSeconds)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        guard let data = try? encoder.encode(dto),
              let json = String(data: data, encoding: .utf8)
        else { return "{}" }
        return json
    }

    public func importCurveJSON(_ raw: String) {
        guard let data = raw.data(using: .utf8) else {
            showToast("无效的文本格式", style: .error)
            return
        }
        let floor = minimumAllowedCurveBound
        if let decoded = try? JSONDecoder().decode(SavedWindCurve.self, from: data),
           decoded.points.count == 128
        {
            let safePoints = decoded.points.map { max(floor, min(100, $0)) }
            draftCurve = NaturalWindCurve(points: safePoints, totalSeconds: decoded.totalSeconds)
            hasUnsavedCurveChanges = true
            phaseTracker.reset()
            lockedNaturalWindIndex = nil
            scheduleRealtimeCurveSync(delay: .zero)
            showToast("已导入曲线「\(decoded.name)」", style: .success)
            return
        }
        if let rawPoints = try? JSONDecoder().decode([Int].self, from: data),
           rawPoints.count == 128
        {
            let safePoints = rawPoints.map { max(floor, min(100, $0)) }
            draftCurve = NaturalWindCurve(points: safePoints, totalSeconds: 256)
            hasUnsavedCurveChanges = true
            phaseTracker.reset()
            lockedNaturalWindIndex = nil
            scheduleRealtimeCurveSync(delay: .zero)
            showToast("已导入 128 点曲线", style: .success)
            return
        }
        showToast("JSON 格式不正确，需要包含 128 个 0~100 整数点", style: .error)
    }

    // MARK: - BLE Diagnostics (Lazy On-Demand Trace Subscription)

    public func startObservingTraces() {
        traceStreamTask?.cancel()
        let client = activeClient
        traceStreamTask = Task { [weak self] in
            for await batch in client.traces {
                guard !Task.isCancelled, let self else { break }
                self.traces = batch
            }
        }
    }

    public func stopObservingTraces() {
        traceStreamTask?.cancel()
        traceStreamTask = nil
    }

    public func runCharacteristicDump() async {
        isDumpingCharacteristics = true
        defer { isDumpingCharacteristics = false }
        characteristicDumps = await activeClient.dumpAllCharacteristics()
        if characteristicDumps.isEmpty {
            showToast("请先连接风扇设备再执行诊断", style: .warning)
        } else {
            showToast("已读取 \(characteristicDumps.count) 个特征", style: .success)
        }
    }

    public func formattedDiagnosticsReport() -> String {
        var lines: [String] = []
        lines.append("# WITRN BLE Diagnostics Report")
        lines.append("- Device: \(snapshot.deviceName) (\(snapshot.isSimulated ? "Virtual" : "Hardware"))")
        lines.append("- Firmware: \(snapshot.firmwareVersion?.displayTag ?? "Unknown")")
        lines.append("- SN: \(snapshot.shortSerialNumber ?? "Unknown")")
        lines.append("")
        lines.append("## Characteristics")
        for item in characteristicDumps {
            let err = item.error.map { " ERROR: \($0)" } ?? ""
            lines.append("- \(item.serviceUUID)/\(item.characteristicUUID) [\(item.propertiesSummary)] (\(item.byteCount)B): `\(item.hexString)`\(err)")
        }
        lines.append("")
        lines.append("## Recent Traces (\(traces.count))")
        for entry in traces.suffix(40) {
            let err = entry.errorMessage.map { " ERR=\($0)" } ?? ""
            lines.append("- [\(entry.direction.rawValue)] \(entry.characteristicUUID) \(entry.summary) (\(String(format: "%.1f", entry.durationMs))ms) `\(entry.hexPayload)`\(err)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Toast

    public func showToast(_ message: String, style: FanToast.Style = .info) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            activeToast = FanToast(message: message, style: style)
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self?.activeToast = nil
            }
        }
    }

    // MARK: - Stream Binding

    private func bindStreams(to client: any FanDeviceClient) {
        for task in streamTasks { task.cancel() }
        streamTasks.removeAll()

        streamTasks.append(Task { [weak self] in
            for await incoming in client.snapshots {
                guard !Task.isCancelled, let self else { break }
                let now = Date()
                var merged = incoming
                if now < self.speedGuardUntil {
                    merged.speedPercent = self.snapshot.speedPercent
                }
                if now < self.controlGuardUntil {
                    merged.gear = self.snapshot.gear
                    merged.isNaturalWindOn = self.snapshot.isNaturalWindOn
                    merged.isTurboOn = self.snapshot.isTurboOn
                    merged.isLightOn = self.snapshot.isLightOn
                    merged.timerRemainingSeconds = self.snapshot.timerRemainingSeconds
                }
                if now < self.settingsGuardUntil {
                    merged.shutdownDelaySeconds = self.snapshot.shutdownDelaySeconds
                    merged.gearDownMode = self.snapshot.gearDownMode
                    merged.isEcoModeOn = self.snapshot.isEcoModeOn
                    merged.isBleSnBroadcastOn = self.snapshot.isBleSnBroadcastOn
                }

                // Skip redundant @Observable writes when only lastUpdatedAt changed
                var comparableNew = merged
                comparableNew.lastUpdatedAt = nil
                var comparableOld = self.snapshot
                comparableOld.lastUpdatedAt = nil
                let wasNatureOn = self.snapshot.isNaturalWindOn
                if comparableNew != comparableOld {
                    self.snapshot = merged
                }

                if !self.hasUnsavedCurveChanges, let devCurve = merged.deviceCurve, self.draftCurve != devCurve {
                    self.draftCurve = devCurve
                }
                if !self.hasUnsavedCalibrationChanges, self.draftSpeedCalibration != merged.speedCalibration {
                    self.draftSpeedCalibration = merged.speedCalibration
                }

                // Enforce curve lower-bound >= 1% whenever always-on Bluetooth is disabled
                if merged.shutdownDelaySeconds > 0 {
                    if self.curveGeneratorConfig.lowerBound < 1 {
                        self.curveGeneratorConfig.lowerBound = 1
                    }
                    if self.draftCurve.points.contains(where: { $0 == 0 }) {
                        let clamped = self.draftCurve.points.map { max(1, $0) }
                        self.draftCurve = NaturalWindCurve(points: clamped, totalSeconds: self.draftCurve.totalSeconds)
                    }
                }

                // Phase-lock natural wind playback cursor using real measured FFF3 speed readings
                if merged.isNaturalWindOn {
                    if !wasNatureOn {
                        self.phaseTracker.reset()
                    }
                    let curveToMatch = merged.deviceCurve ?? self.draftCurve
                    let newIdx = self.phaseTracker.observe(
                        measuredSpeed: merged.speedPercent,
                        in: curveToMatch.points,
                        totalSeconds: curveToMatch.totalSeconds
                    )
                    if self.lockedNaturalWindIndex != newIdx {
                        self.lockedNaturalWindIndex = newIdx
                    }
                } else if wasNatureOn || self.lockedNaturalWindIndex != nil {
                    self.phaseTracker.reset()
                    self.lockedNaturalWindIndex = nil
                }
            }
        })

        streamTasks.append(Task { [weak self] in
            for await state in client.connectionStates {
                guard !Task.isCancelled, let self else { break }
                self.connectionState = state
            }
        })

        streamTasks.append(Task { [weak self] in
            for await state in client.adapterStates {
                guard !Task.isCancelled, let self else { break }
                self.adapterState = state
            }
        })

        streamTasks.append(Task { [weak self] in
            for await devices in client.discoveredDevices {
                guard !Task.isCancelled, let self else { break }
                self.discoveredDevices = devices
            }
        })

        if traceStreamTask != nil {
            startObservingTraces()
        }
    }

    #if DEBUG
    public func enterDebugConnectingPreview(deviceName: String, stage: String) {
        connectionState = .connecting(deviceName: deviceName, stage: stage)
    }
    #endif
}
