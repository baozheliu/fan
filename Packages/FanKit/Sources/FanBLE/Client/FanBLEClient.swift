import FanDomain
import Foundation

/// High-level, concurrency-safe BLE session controller for WITRN W96D / W96P / W66D fans.
///
/// Key guarantees:
/// - Serialized GATT priority queue (`Write > Read > Poll`) with generation-token isolation.
/// - Latest-value-wins coalescing for high-frequency speed slider drags.
/// - Automatic 0-gear wake-up & 100ms mutual-exclusion switching (Speed/Gear <-> NaturalWind <-> Turbo).
/// - `FFF7` 4B/5B Read-Modify-Write preservation and `FFE3` 128B MTU check + read-back verification.
/// - Graceful degradation when `FEE0` is absent, and exponential backoff auto-reconnect on unexpected drop.
public actor FanBLEClient: FanDeviceClient {
    private let transport: any BLETransport
    private let scheduler = GattScheduler()
    private let traceBuffer: BLETraceBuffer
    private var speedCoalescer: WriteCoalescer<Int>?

    private var descriptors: [String: GATTCharacteristicDescriptor] = [:]
    private var snapshot = FanSnapshot()
    private var connectionState: ConnectionState = .disconnected
    private var activeDevice: DiscoveredFanDevice?
    private var userInitiatedDisconnect = false
    private var pollingPaused = false

    private var turboDurationByteWidth: Int = 2
    private var speedCalibRawLength: Int = 4
    private var speedCalibFifthByte: UInt8?

    private var pollingTask: Task<Void, Never>?
    private var fastSpeedTask: Task<Void, Never>?
    private var speedNotifyTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var disconnectListenerTask: Task<Void, Never>?

    private var snapshotContinuations: [UUID: AsyncStream<FanSnapshot>.Continuation] = [:]
    private var connectionContinuations: [UUID: AsyncStream<ConnectionState>.Continuation] = [:]

    private let mutexSwitchDelay: Duration
    private let defaultTimeout: Duration = .seconds(3)

    public init(
        transport: any BLETransport,
        mutexSwitchDelay: Duration = .milliseconds(100),
        speedCoalesceWindow: Duration = .milliseconds(90),
        logFileURL: URL? = nil
    ) {
        self.transport = transport
        self.traceBuffer = BLETraceBuffer(capacity: 200, logFileURL: logFileURL)
        self.mutexSwitchDelay = mutexSwitchDelay

        let weakBox = WeakClientBox()
        let coalescer = WriteCoalescer<Int>(window: speedCoalesceWindow) { speed in
            guard let client = weakBox.client else { return }
            try await client.performSetSpeed(speed)
        }
        self.speedCoalescer = coalescer
        weakBox.client = self

        Task { await self.startDisconnectWatcher() }
    }

    deinit {
        pollingTask?.cancel()
        fastSpeedTask?.cancel()
        speedNotifyTask?.cancel()
        reconnectTask?.cancel()
        disconnectListenerTask?.cancel()
    }

    // MARK: - Streams

    public nonisolated var adapterStates: AsyncStream<BluetoothAdapterState> {
        transport.adapterStateStream
    }

    public nonisolated var discoveredDevices: AsyncStream<[DiscoveredFanDevice]> {
        transport.discoveredDevicesStream
    }

    public nonisolated var snapshots: AsyncStream<FanSnapshot> {
        AsyncStream { continuation in
            Task { await self.registerSnapshotStream(continuation) }
        }
    }

    public nonisolated var connectionStates: AsyncStream<ConnectionState> {
        AsyncStream { continuation in
            Task { await self.registerConnectionStream(continuation) }
        }
    }

    public nonisolated var traces: AsyncStream<[BLETraceEntry]> {
        AsyncStream { continuation in
            Task {
                let inner = await self.traceBuffer.stream()
                for await batch in inner {
                    continuation.yield(batch)
                }
                continuation.finish()
            }
        }
    }

    // MARK: - Scanning & Connection Lifecycle

    public func startScanning() async throws {
        reconnectTask?.cancel()
        reconnectTask = nil
        if !connectionState.isConnected {
            publishConnectionState(.scanning)
        }
        await traceBuffer.record(direction: .lifecycle, characteristicUUID: "FFF0", summary: "开始扫描 WITRN 风扇")
        do {
            try await transport.startScan(serviceUUIDs: [GATTUUIDs.Service.main])
        } catch {
            if !connectionState.isConnected {
                publishConnectionState(.disconnected)
            }
            await traceBuffer.record(direction: .lifecycle, characteristicUUID: "FFF0", summary: "扫描失败", errorMessage: error.localizedDescription)
            throw error
        }
    }

    public func stopScanning() async {
        await transport.stopScan()
        if case .scanning = connectionState {
            publishConnectionState(.disconnected)
        }
    }

    public func connect(to device: DiscoveredFanDevice) async throws {
        userInitiatedDisconnect = false
        reconnectTask?.cancel()
        reconnectTask = nil
        pollingTask?.cancel()
        pollingTask = nil
        fastSpeedTask?.cancel()
        fastSpeedTask = nil
        speedNotifyTask?.cancel()
        speedNotifyTask = nil
        await speedCoalescer?.cancelAll()
        await scheduler.invalidateSession(error: FanBLEError.cancelled)

        publishConnectionState(.connecting(deviceName: device.name, stage: "正在建立蓝牙连接…"))
        await traceBuffer.record(direction: .lifecycle, characteristicUUID: "SYS", summary: "连接 \(device.name)")

        do {
            let connectedDevice = try await transport.connect(deviceId: device.id, timeout: .seconds(10))
            publishConnectionState(.connecting(deviceName: connectedDevice.name, stage: "正在发现风扇服务…"))
            let discovered = try await transport.discoverCharacteristics(serviceUUIDs: GATTUUIDs.Service.all)
            descriptors = Dictionary(uniqueKeysWithValues: discovered.map { ($0.uuid.uppercased(), $0) })
            activeDevice = connectedDevice

            let maxWR = await transport.maximumWriteLength(withResponse: true)
            let maxWNR = await transport.maximumWriteLength(withResponse: false)
            let gattSummary = discovered
                .sorted { $0.uuid < $1.uuid }
                .map { "\(GATTUUIDs.shortLabel(for: $0.uuid))[\($0.properties.summary)]" }
                .joined(separator: " ")
            await traceBuffer.record(
                direction: .lifecycle,
                characteristicUUID: "GATT",
                summary: "发现 \(discovered.count) 特征 (maxWR=\(maxWR)B, maxWNR=\(maxWNR)B): \(gattSummary)"
            )

            snapshot = FanSnapshot(
                deviceId: connectedDevice.id,
                deviceName: connectedDevice.name,
                isSimulated: connectedDevice.isSimulated || transport.isSimulated
            )

            publishConnectionState(.connecting(deviceName: connectedDevice.name, stage: "正在同步风扇状态…"))
            let gen = await scheduler.currentGeneration
            try await performFastConnectSync(generation: gen)

            publishConnectionState(.connected)
            await traceBuffer.record(
                direction: .lifecycle,
                characteristicUUID: "SYS",
                summary: "连接就绪 (\(connectedDevice.name))"
            )
            // Complete secondary sync in preemptible micro-tasks so user taps NEVER wait behind 2s sync
            Task { [weak self] in
                await self?.performDeferredSync(generation: gen)
            }
            startSpeedNotifyWatcherIfSupported(generation: gen)
            startPollingLoop(generation: gen)
        } catch {
            await transport.disconnect()
            descriptors.removeAll()
            publishConnectionState(.failed(error.localizedDescription))
            await traceBuffer.record(direction: .lifecycle, characteristicUUID: "SYS", summary: "连接失败", errorMessage: error.localizedDescription)
            throw error
        }
    }

    public func reconnectLastDevice(id: UUID) async throws {
        let placeholder = DiscoveredFanDevice(id: id, name: "W96D", rssi: -60, isSimulated: transport.isSimulated)
        try await connect(to: placeholder)
    }

    public func disconnect(userInitiated: Bool) async {
        userInitiatedDisconnect = userInitiated
        reconnectTask?.cancel()
        reconnectTask = nil
        pollingTask?.cancel()
        pollingTask = nil
        fastSpeedTask?.cancel()
        fastSpeedTask = nil
        speedNotifyTask?.cancel()
        speedNotifyTask = nil
        await speedCoalescer?.cancelAll()
        await scheduler.invalidateSession(error: FanBLEError.disconnected)
        await transport.disconnect()
        descriptors.removeAll()
        activeDevice = nil
        snapshot = FanSnapshot()
        publishSnapshot()
        publishConnectionState(.disconnected)
        await traceBuffer.record(direction: .lifecycle, characteristicUUID: "SYS", summary: userInitiated ? "已手动断开连接" : "连接已断开")
    }

    public func setPollingPaused(_ paused: Bool) async {
        pollingPaused = paused
    }

    // MARK: - Control Commands

    public func refreshAll() async throws {
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .read, expectedGeneration: gen) { [self] in
            try await self.executeRefreshAll()
        }
    }

    public func setGear(_ gear: Int) async throws {
        let valid = try FanValidation.validateGear(gear)
        try ensureConnected()
        await speedCoalescer?.cancelAll()
        let gen = await scheduler.currentGeneration

        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetGear(valid)
        }
    }

    public func setSpeed(_ percent: Int, commitImmediately: Bool) async throws {
        let valid = try FanValidation.validateSpeed(percent)
        try ensureConnected()
        snapshot.speedPercent = valid
        if valid == 0 { snapshot.gear = 0 }
        publishSnapshot()

        guard let speedCoalescer else {
            try await performSetSpeed(valid)
            return
        }
        try await speedCoalescer.submit(valid, flushImmediately: commitImmediately)
    }

    public func setNaturalWind(_ enabled: Bool) async throws {
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetNaturalWind(enabled)
        }
    }

    public func setTurbo(_ enabled: Bool) async throws {
        try ensureConnected()
        guard snapshot.capabilities.supportsTurbo else {
            throw FanBLEError.operationUnsupported("Turbo 模式")
        }
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetTurbo(enabled)
        }
    }

    public func setTurboDuration(_ seconds: Int) async throws {
        try ensureConnected()
        let maxSec = max(199, snapshot.capabilities.turboTimeMaxSeconds)
        let payload = try WITRNProtocol.encodeTurboDuration(seconds, byteWidth: turboDurationByteWidth)
        let valid = try FanValidation.validateTurboSeconds(seconds, maxSeconds: maxSec)
        let gen = await scheduler.currentGeneration

        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetTurboDuration(valid: valid, payload: payload)
        }
    }

    public func setTimerSeconds(_ seconds: Int) async throws {
        let valid = try FanValidation.validateTimerSeconds(seconds)
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetTimerSeconds(valid)
        }
    }

    public func setLight(_ on: Bool) async throws {
        try ensureConnected()
        guard snapshot.capabilities.supportsLight else {
            throw FanBLEError.operationUnsupported("灯光/夜间模式")
        }
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetLight(on)
        }
    }

    public func setGearDownMode(_ mode: GearDownMode) async throws {
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetGearDownMode(mode)
        }
    }

    public func setShutdownDelay(_ seconds: Int) async throws {
        let normalized = try FanValidation.normalizeShutdownDelay(seconds)
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetShutdownDelay(normalized)
        }
    }

    /// Read-Modify-Write for `FFF7`, preserving 5-byte V1.9/V2.0 Eco Mode layout when present.
    public func setSpeedCalibration(_ speeds: [Int], ecoMode: Bool?) async throws {
        _ = try FanValidation.validateSpeedCalibration(speeds)
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetSpeedCalibration(speeds, ecoMode: ecoMode)
        }
    }

    public func setEcoMode(_ enabled: Bool) async throws {
        try ensureConnected()
        if !snapshot.capabilities.supportsEcoMode {
            // Probe FFF7 on demand in case deferred sync is still in flight right after fast connect
            if let calibData = try? await tracedRead(GATTUUIDs.Characteristic.speedCalibration, label: "按需探测 FFF7 节能位"),
               let parsed = try? WITRNProtocol.parseSpeedCalibration(calibData),
               parsed.rawLength >= 5
            {
                speedCalibRawLength = parsed.rawLength
                speedCalibFifthByte = calibData[calibData.startIndex + 4]
                snapshot.speedCalibration = parsed.speeds
                snapshot.speedCalibrationRawByteCount = parsed.rawLength
                snapshot.capabilities.supportsEcoMode = true
            }
        }
        guard snapshot.capabilities.supportsEcoMode else {
            throw FanBLEError.operationUnsupported("节能模式 (需 V1.9+ 固件)")
        }
        try await setSpeedCalibration(snapshot.speedCalibration, ecoMode: enabled)
    }

    public func setBatteryCapacityMwh(_ mwh: Int) async throws {
        let payload = try WITRNProtocol.encodeBatteryCapacityCommand(mwh: mwh)
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetBatteryCapacity(mwh: mwh, payload: payload)
        }
    }

    public func clearBatteryStats() async throws {
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeClearBatteryStats()
        }
    }

    public func setBleSnBroadcast(_ enabled: Bool) async throws {
        try ensureConnected()
        guard snapshot.capabilities.supportsBleSn else {
            throw FanBLEError.operationUnsupported("蓝牙广播序列号")
        }
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetBleSnBroadcast(enabled)
        }
    }

    public func readNaturalWindCurve() async throws -> NaturalWindCurve {
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        return try await scheduler.enqueue(priority: .read, expectedGeneration: gen) { [self] in
            try await self.executeReadNaturalWindCurve()
        }
    }

    public func writeNaturalWindCurve(_ curve: NaturalWindCurve, persistToFlash: Bool) async throws {
        let payload = try WITRNProtocol.encodeNaturalWindCurve(curve)
        try ensureConnected()
        let gen = await scheduler.currentGeneration

        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeWriteNaturalWindCurve(curve: curve, payload: payload, persistToFlash: persistToFlash)
        }
    }

    public func persistNaturalWindCurveToFlash() async throws {
        try ensureConnected()
        guard snapshot.capabilities.supportsSaveCurve else { return }
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.writeWithRetry(
                GATTUUIDs.Characteristic.natureWindCtrl,
                data: WITRNProtocol.encodeNatureWindSaveCommand(),
                withResponse: true,
                label: "静默保存自然风曲线到设备 Flash"
            )
        }
    }

    public func restoreDefaultNaturalWindCurve() async throws -> NaturalWindCurve {
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        return try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeRestoreDefaultNaturalWindCurve()
        }
    }

    public func dumpAllCharacteristics() async -> [CharacteristicDump] {
        guard connectionState.isConnected else { return [] }
        let sorted = descriptors.values.sorted {
            if $0.serviceUUID != $1.serviceUUID { return $0.serviceUUID < $1.serviceUUID }
            return $0.uuid < $1.uuid
        }
        var dumps: [CharacteristicDump] = []
        for desc in sorted {
            let shortService = GATTUUIDs.shortLabel(for: desc.serviceUUID)
            let shortChar = GATTUUIDs.shortLabel(for: desc.uuid)
            guard desc.properties.contains(.read) else {
                dumps.append(CharacteristicDump(
                    serviceUUID: shortService,
                    characteristicUUID: shortChar,
                    propertiesSummary: desc.properties.summary,
                    byteCount: 0,
                    hexString: "(不可读)",
                    asciiPreview: ""
                ))
                continue
            }
            do {
                let data = try await tracedRead(desc.uuid, label: "诊断读取 \(shortChar)")
                dumps.append(CharacteristicDump(
                    serviceUUID: shortService,
                    characteristicUUID: shortChar,
                    propertiesSummary: desc.properties.summary,
                    byteCount: data.count,
                    hexString: data.hexString,
                    asciiPreview: data.asciiPreview
                ))
            } catch {
                dumps.append(CharacteristicDump(
                    serviceUUID: shortService,
                    characteristicUUID: shortChar,
                    propertiesSummary: desc.properties.summary,
                    byteCount: 0,
                    hexString: "",
                    asciiPreview: "",
                    error: error.localizedDescription
                ))
            }
        }
        return dumps
    }

    // MARK: - Actor-Isolated Execution Helpers

    private func executeRefreshAll() async throws {
        try await readControlGroup()
        try await readTelemetryGroup()
        try await readSettingsGroup()
    }

    private func executeSetGear(_ gear: Int) async throws {
        try await disableMutexModesIfNeeded()
        try await writeWithRetry(GATTUUIDs.Characteristic.powerGear, data: Data([UInt8(gear)]), withResponse: true, label: "设置挡位 \(gear)")
        snapshot.gear = gear
        if gear == 0 {
            snapshot.speedPercent = 0
        } else if gear <= snapshot.speedCalibration.count {
            snapshot.speedPercent = snapshot.speedCalibration[gear - 1]
        }
        publishSnapshot()
        // Lightweight single-characteristic readback instead of full 7-read group
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.fanSpeed, label: "回读风速"), let v = d.first {
            snapshot.speedPercent = min(100, Int(v))
            publishSnapshot()
        }
    }

    private func performSetSpeed(_ percent: Int) async throws {
        try ensureConnected()
        let gen = await scheduler.currentGeneration
        try await scheduler.enqueue(priority: .write, expectedGeneration: gen) { [self] in
            try await self.executeSetSpeed(percent)
        }
    }

    private func executeSetSpeed(_ percent: Int) async throws {
        if snapshot.gear == 0 && percent > 0 && snapshot.capabilities.supportsGear {
            try await writeWithRetry(GATTUUIDs.Characteristic.powerGear, data: Data([0x01]), withResponse: true, label: "0档起转唤醒")
            snapshot.gear = 1
        }
        try await disableMutexModesIfNeeded()
        do {
            try await tracedWrite(GATTUUIDs.Characteristic.fanSpeed, data: Data([UInt8(percent)]), withResponse: false, label: "调速 \(percent)%")
        } catch {
            try await writeWithRetry(GATTUUIDs.Characteristic.fanSpeed, data: Data([UInt8(percent)]), withResponse: true, label: "调速(应答回退) \(percent)%")
        }
        snapshot.speedPercent = percent
        if percent == 0 { snapshot.gear = 0 }
        publishSnapshot()
    }

    private func executeSetNaturalWind(_ enabled: Bool) async throws {
        if enabled {
            if snapshot.gear == 0 && snapshot.capabilities.supportsGear {
                try await writeWithRetry(GATTUUIDs.Characteristic.powerGear, data: Data([0x01]), withResponse: true, label: "自然风唤醒电机")
                snapshot.gear = 1
                try? await Task.sleep(for: mutexSwitchDelay)
            }
            if snapshot.isTurboOn && snapshot.capabilities.supportsTurbo {
                try await writeWithRetry(GATTUUIDs.Characteristic.turboMode, data: Data([0x00]), withResponse: true, label: "互斥关闭 Turbo")
                snapshot.isTurboOn = false
                try? await Task.sleep(for: mutexSwitchDelay)
            }
        }
        try await writeWithRetry(GATTUUIDs.Characteristic.natureWind, data: Data([enabled ? 0x01 : 0x00]), withResponse: true, label: "自然风 \(enabled ? "开" : "关")")
        snapshot.isNaturalWindOn = enabled
        snapshot.naturalWindStartedAt = enabled ? Date() : nil
        publishSnapshot()
        // Single fast FFF3 readback (~60ms) instead of 10-read group (~750ms)
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.fanSpeed, label: "自然风回读风速"), let v = d.first {
            snapshot.speedPercent = min(100, Int(v))
            publishSnapshot()
        }
    }

    private func executeSetTurbo(_ enabled: Bool) async throws {
        if enabled {
            if snapshot.gear == 0 && snapshot.capabilities.supportsGear {
                try await writeWithRetry(GATTUUIDs.Characteristic.powerGear, data: Data([0x01]), withResponse: true, label: "Turbo 唤醒电机")
                snapshot.gear = 1
            }
            if snapshot.isNaturalWindOn && snapshot.capabilities.supportsNaturalWind {
                try await writeWithRetry(GATTUUIDs.Characteristic.natureWind, data: Data([0x00]), withResponse: true, label: "互斥关闭自然风")
                snapshot.isNaturalWindOn = false
                try? await Task.sleep(for: mutexSwitchDelay)
            }
        }
        try await writeWithRetry(GATTUUIDs.Characteristic.turboMode, data: Data([enabled ? 0x01 : 0x00]), withResponse: true, label: "Turbo \(enabled ? "开" : "关")")
        snapshot.isTurboOn = enabled
        publishSnapshot()
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.fanSpeed, label: "Turbo 回读风速"), let v = d.first {
            snapshot.speedPercent = min(100, Int(v))
            publishSnapshot()
        }
    }

    private func executeSetTurboDuration(valid: Int, payload: Data) async throws {
        try await writeWithRetry(GATTUUIDs.Characteristic.turboTime, data: payload, withResponse: true, label: "设置 Turbo 时长 \(valid)s")
        if let readBack = try? await tracedRead(GATTUUIDs.Characteristic.turboTime, label: "回读 Turbo 时长"),
           let parsed = try? WITRNProtocol.parseTurboDuration(readBack)
        {
            snapshot.turboDurationSeconds = parsed.seconds
        } else {
            snapshot.turboDurationSeconds = valid == 0 ? 199 : valid
        }
        publishSnapshot()
    }

    private func executeSetTimerSeconds(_ valid: Int) async throws {
        try await writeWithRetry(GATTUUIDs.Characteristic.timer, data: WITRNProtocol.packUInt16BE(valid), withResponse: true, label: "设置定时 \(valid)s")
        snapshot.timerRemainingSeconds = valid
        publishSnapshot()
    }

    private func executeSetLight(_ on: Bool) async throws {
        try await writeWithRetry(GATTUUIDs.Characteristic.lightControl, data: Data([on ? 0x01 : 0x00]), withResponse: true, label: on ? "恢复灯光" : "关闭灯光/夜间模式")
        snapshot.isLightOn = on
        publishSnapshot()
    }

    private func executeSetGearDownMode(_ mode: GearDownMode) async throws {
        try await writeWithRetry(GATTUUIDs.Characteristic.gearDownMode, data: Data([mode.rawValue]), withResponse: true, label: "按键减档行为 \(mode.displayName)")
        snapshot.gearDownMode = mode
        publishSnapshot()
    }

    private func executeSetShutdownDelay(_ normalized: Int) async throws {
        let payload = WITRNProtocol.packUInt16BE(normalized)
        for attempt in 1...3 {
            try await writeWithRetry(GATTUUIDs.Characteristic.shutdownDelay, data: payload, withResponse: true, label: "设置休眠延时 \(normalized)s")
            let readBack = try await tracedRead(GATTUUIDs.Characteristic.shutdownDelay, label: "回读休眠延时")
            let actual = Int(try WITRNProtocol.readUInt16BE(readBack, at: 0))
            if actual == normalized {
                snapshot.shutdownDelaySeconds = actual
                publishSnapshot()
                return
            }
            if attempt == 3 {
                snapshot.shutdownDelaySeconds = actual
                publishSnapshot()
                throw FanBLEError.verificationMismatch(expected: "\(normalized)s", actual: "\(actual)s")
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    private func executeSetSpeedCalibration(_ speeds: [Int], ecoMode: Bool?) async throws {
        if let existing = try? await tracedRead(GATTUUIDs.Characteristic.speedCalibration, label: "RMW 预读 FFF7") {
            speedCalibRawLength = existing.count
            speedCalibFifthByte = existing.count >= 5 ? existing[existing.startIndex + 4] : nil
        }
        let payload = try WITRNProtocol.encodeSpeedCalibration(
            speeds: speeds,
            ecoMode: ecoMode,
            existingRawLength: speedCalibRawLength,
            existingFifthByte: speedCalibFifthByte
        )
        try await writeWithRetry(GATTUUIDs.Characteristic.speedCalibration, data: payload, withResponse: true, label: "写入 FFF7 (\(payload.count)B)")
        let readBack = try await tracedRead(GATTUUIDs.Characteristic.speedCalibration, label: "回读 FFF7")
        let parsed = try WITRNProtocol.parseSpeedCalibration(readBack)
        speedCalibRawLength = parsed.rawLength
        speedCalibFifthByte = readBack.count >= 5 ? readBack[readBack.startIndex + 4] : nil
        snapshot.speedCalibration = parsed.speeds
        snapshot.speedCalibrationRawByteCount = parsed.rawLength
        if let parsedEco = parsed.ecoMode {
            snapshot.isEcoModeOn = parsedEco
        }
        publishSnapshot()
    }

    private func executeSetBatteryCapacity(mwh: Int, payload: Data) async throws {
        try await writeWithRetry(GATTUUIDs.Characteristic.batteryInfo, data: payload, withResponse: true, label: "设置电池容量 \(mwh)mWh")
        try? await readTelemetryGroup()
    }

    private func executeClearBatteryStats() async throws {
        try await writeWithRetry(GATTUUIDs.Characteristic.batteryInfo, data: WITRNProtocol.encodeClearBatteryStatsCommand(), withResponse: true, label: "清零电池统计")
        try? await readTelemetryGroup()
    }

    private func executeSetBleSnBroadcast(_ enabled: Bool) async throws {
        try await writeWithRetry(GATTUUIDs.Characteristic.bleNameSn, data: WITRNProtocol.encodeBleSnCommand(enabled: enabled), withResponse: true, label: "BLE_SN=\(enabled ? 1 : 0)")
        if let readBack = try? await tracedRead(GATTUUIDs.Characteristic.bleNameSn, label: "回读 FFC1"),
           let value = try? WITRNProtocol.parseBleSn(readBack)
        {
            snapshot.isBleSnBroadcastOn = value
        } else {
            snapshot.isBleSnBroadcastOn = enabled
        }
        publishSnapshot()
    }

    private func executeReadNaturalWindCurve() async throws -> NaturalWindCurve {
        let data = try await tracedRead(GATTUUIDs.Characteristic.natureWindCurve, label: "读取自然风曲线")
        let curve = try WITRNProtocol.parseNaturalWindCurve(data)
        snapshot.deviceCurve = curve
        publishSnapshot()
        return curve
    }

    private func executeWriteNaturalWindCurve(
        curve: NaturalWindCurve,
        payload: Data,
        persistToFlash: Bool
    ) async throws {
        let charProps = descriptors[GATTUUIDs.Characteristic.natureWindCurve]?.properties ?? []
        let canWriteWithResp = charProps.contains(.write)
        let canWriteWithoutResp = charProps.contains(.writeWithoutResponse)
        let maxWithResp = await transport.maximumWriteLength(withResponse: true)
        let maxWithoutResp = await transport.maximumWriteLength(withResponse: false)

        await traceBuffer.record(
            direction: .lifecycle,
            characteristicUUID: "FFE3",
            summary: "准备写入 128B 曲线 (props=\(charProps.summary), maxWR=\(maxWithResp)B, maxWNR=\(maxWithoutResp)B)"
        )

        var wroteViaLongWrite = false
        if canWriteWithResp {
            // Let CoreBluetooth perform standard BLE ATT Long Write (Prepare Write + Execute Write)
            // even if conservative MTU reporting shows 20B.
            do {
                try await writeWithRetry(
                    GATTUUIDs.Characteristic.natureWindCurve,
                    data: payload,
                    withResponse: true,
                    label: "写入 128B 曲线(应答/长写)"
                )
                wroteViaLongWrite = true
            } catch {
                if !canWriteWithoutResp {
                    throw error
                }
            }
        }

        if !wroteViaLongWrite {
            guard canWriteWithoutResp else {
                throw FanBLEError.operationUnsupported("FFE3 不支持写入 (\(charProps.summary))")
            }
            if maxWithoutResp >= payload.count {
                try await writeWithRetry(
                    GATTUUIDs.Characteristic.natureWindCurve,
                    data: payload,
                    withResponse: false,
                    label: "写入 128B 曲线(无应答)"
                )
            } else {
                let chunkSize = max(1, min(20, maxWithoutResp))
                var offset = 0
                while offset < payload.count {
                    let end = min(payload.count, offset + chunkSize)
                    let chunk = payload.subdata(in: offset..<end)
                    try await tracedWrite(
                        GATTUUIDs.Characteristic.natureWindCurve,
                        data: chunk,
                        withResponse: false,
                        label: "分包写入曲线 \(offset)..<\(end)"
                    )
                    offset = end
                    if offset < payload.count {
                        try? await Task.sleep(for: .milliseconds(25))
                    }
                }
            }
        }

        // For instant RAM preview when writeWithResponse succeeded, skip the extra 100ms + 128B readback round-trip
        // so real-time hand-drawing stays snappy; always run full readback verification when persisting to Flash or chunking.
        let needsReadback = persistToFlash || !wroteViaLongWrite
        let verifiedCurve: NaturalWindCurve
        if needsReadback {
            try? await Task.sleep(for: .milliseconds(100))
            let verifyData = try await tracedRead(GATTUUIDs.Characteristic.natureWindCurve, label: "回读校验 128B 曲线")
            let readCurve = try WITRNProtocol.parseNaturalWindCurve(verifyData)
            if readCurve.points != curve.points {
                if !wroteViaLongWrite && maxWithoutResp < payload.count {
                    throw FanBLEError.mtuExceeded(required: payload.count, maxSupported: maxWithoutResp)
                }
                throw FanBLEError.verificationMismatch(expected: "128 点一致", actual: "部分点位不匹配")
            }
            verifiedCurve = readCurve
        } else {
            verifiedCurve = curve
        }

        if persistToFlash && snapshot.capabilities.supportsSaveCurve {
            try await writeWithRetry(
                GATTUUIDs.Characteristic.natureWindCtrl,
                data: WITRNProtocol.encodeNatureWindSaveCommand(),
                withResponse: true,
                label: "保存自然风曲线到设备 Flash"
            )
        }
        snapshot.deviceCurve = verifiedCurve
        publishSnapshot()
    }

    private func executeRestoreDefaultNaturalWindCurve() async throws -> NaturalWindCurve {
        try await writeWithRetry(
            GATTUUIDs.Characteristic.natureWindCtrl,
            data: WITRNProtocol.encodeNatureWindRestoreDefaultCommand(),
            withResponse: true,
            label: "恢复默认自然风曲线"
        )
        try? await Task.sleep(for: .milliseconds(150))
        let data = try await tracedRead(GATTUUIDs.Characteristic.natureWindCurve, label: "读取默认曲线")
        let curve = try WITRNProtocol.parseNaturalWindCurve(data)
        snapshot.deviceCurve = curve
        publishSnapshot()
        return curve
    }

    private func executePollTick(includeSettings: Bool) async {
        try? await readControlGroup(publish: false)
        try? await readTelemetryGroup(publish: false)
        if includeSettings {
            try? await readSettingsGroup(publish: false)
        }
        snapshot.lastUpdatedAt = Date()
        publishSnapshot()
    }

    // MARK: - Two-Phase Fast Connect & Polling

    /// Phase 1 (~300ms): resolves baseline capabilities and reads essential live control + battery state
    /// so the scanner dismisses immediately without freezing the UI.
    private func performFastConnectSync(generation: UInt64) async throws {
        snapshot.capabilities = CapabilityResolver.resolve(
            descriptors: descriptors,
            firmwareVersion: nil,
            turboDurationByteWidth: nil,
            speedCalibByteWidth: nil
        )

        if let d = try? await tracedRead(GATTUUIDs.Characteristic.powerGear, label: "快速读挡位"), let v = d.first {
            snapshot.gear = Int(v)
        }
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.fanSpeed, label: "快速读风速"), let v = d.first {
            snapshot.speedPercent = min(100, Int(v))
        }
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.natureWind, label: "快速读自然风"), let v = d.first {
            snapshot.isNaturalWindOn = v != 0
            snapshot.naturalWindStartedAt = snapshot.isNaturalWindOn ? Date() : nil
        }
        if snapshot.capabilities.supportsBattery,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.batteryInfo, label: "快速读电池"),
           let bat = try? WITRNProtocol.parseBatteryInfo(d)
        {
            snapshot.battery = bat
        }
        if snapshot.capabilities.supportsMotorInfo,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.motorInfo, label: "快速读电机"),
           let motor = try? WITRNProtocol.parseMotorInfo(d)
        {
            snapshot.motor = motor
            snapshot.isCompatMode = motor.isCompatMode
        }

        snapshot.lastUpdatedAt = Date()
        publishSnapshot()
    }

    /// Phase 2 (preemptible micro-tasks): each step yields the scheduler so `.write` taps preempt within <= 1 RTT (~70ms).
    private func syncPowerStatusStep() async {
        guard snapshot.capabilities.supportsPowerStatus,
              let d = try? await tracedRead(GATTUUIDs.Characteristic.powerStatus, label: "读端口 FFD2"),
              let ps = try? WITRNProtocol.parsePowerStatus(d)
        else { return }
        snapshot.powerStatus = ps
        snapshot.lastUpdatedAt = Date()
        publishSnapshot()
    }

    private func performDeferredSync(generation: UInt64) async {
        // Step 2a: FEE0 firmware version & SN
        _ = try? await scheduler.enqueue(priority: .read, expectedGeneration: generation) { [self] in
            await self.syncFeeVersionStep()
        }
        // Step 2b: FFF8 + FFF7 width probing & capability update
        _ = try? await scheduler.enqueue(priority: .read, expectedGeneration: generation) { [self] in
            await self.syncCapabilitiesProbeStep()
        }
        // Step 2c: Natural wind curve (FFE2 + FFE1 + FFE3)
        _ = try? await scheduler.enqueue(priority: .read, expectedGeneration: generation) { [self] in
            await self.syncNaturalWindCurveStep()
        }
        // Step 2c2: FFD2 power port & charging state
        _ = try? await scheduler.enqueue(priority: .read, expectedGeneration: generation) { [self] in
            await self.syncPowerStatusStep()
        }
        // Step 2d: Remaining settings (FFF5, FFF6, FFC1, FFD4) & timer/turbo/light
        _ = try? await scheduler.enqueue(priority: .read, expectedGeneration: generation) { [self] in
            await self.syncRemainingSecondaryFieldsStep()
        }
    }

    private func syncFeeVersionStep() async {
        let feeInfo = await queryFeeDeviceInfoGracefully()
        snapshot.firmwareVersion = feeInfo.version
        snapshot.serialNumber = feeInfo.serialNumber
        publishSnapshot()
    }

    private func syncCapabilitiesProbeStep() async {
        var turboWidth: Int?
        if let turboTimeData = try? await tracedRead(GATTUUIDs.Characteristic.turboTime, label: "探测 FFF8 宽度"),
           let parsed = try? WITRNProtocol.parseTurboDuration(turboTimeData)
        {
            turboWidth = parsed.byteWidth
            turboDurationByteWidth = parsed.byteWidth
            snapshot.turboDurationSeconds = parsed.seconds
        }

        var calibWidth: Int?
        if let calibData = try? await tracedRead(GATTUUIDs.Characteristic.speedCalibration, label: "探测 FFF7 宽度"),
           let parsed = try? WITRNProtocol.parseSpeedCalibration(calibData)
        {
            calibWidth = parsed.rawLength
            speedCalibRawLength = parsed.rawLength
            speedCalibFifthByte = calibData.count >= 5 ? calibData[calibData.startIndex + 4] : nil
            snapshot.speedCalibration = parsed.speeds
            snapshot.speedCalibrationRawByteCount = parsed.rawLength
            if let eco = parsed.ecoMode { snapshot.isEcoModeOn = eco }
        }

        snapshot.capabilities = CapabilityResolver.resolve(
            descriptors: descriptors,
            firmwareVersion: snapshot.firmwareVersion,
            turboDurationByteWidth: turboWidth,
            speedCalibByteWidth: calibWidth
        )
        publishSnapshot()
    }

    private func syncNaturalWindCurveStep() async {
        guard snapshot.capabilities.supportsReadCurve else { return }
        var totalSec = 256
        if descriptors[GATTUUIDs.Characteristic.natureWindTime]?.properties.contains(.read) == true,
           let timeData = try? await tracedRead(GATTUUIDs.Characteristic.natureWindTime, label: "读自然风总时长 FFE2"),
           let sec = try? WITRNProtocol.readUInt32BE(timeData, at: 0),
           sec > 0
        {
            totalSec = Int(sec)
            snapshot.naturalWindRawTime = sec
        }
        if descriptors[GATTUUIDs.Characteristic.natureWindCount]?.properties.contains(.read) == true,
           let cntData = try? await tracedRead(GATTUUIDs.Characteristic.natureWindCount, label: "读自然风点数 FFE1"),
           let cnt = cntData.first
        {
            snapshot.naturalWindRawCount = Int(cnt)
        }
        if let curveData = try? await tracedRead(GATTUUIDs.Characteristic.natureWindCurve, label: "读自然风曲线 FFE3"),
           var curve = try? WITRNProtocol.parseNaturalWindCurve(curveData)
        {
            curve.totalSeconds = totalSec
            snapshot.deviceCurve = curve
        }
        publishSnapshot()
    }

    private func syncRemainingSecondaryFieldsStep() async {
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.timer, label: "读定时剩余"),
           let sec = try? WITRNProtocol.readUInt16BE(d, at: 0)
        {
            snapshot.timerRemainingSeconds = Int(sec)
        }
        if snapshot.capabilities.supportsReadTurbo,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.turboMode, label: "读 Turbo 开关"),
           let v = d.first
        {
            snapshot.isTurboOn = v != 0
        }
        if descriptors[GATTUUIDs.Characteristic.lightControl]?.properties.contains(.read) == true,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.lightControl, label: "读灯光状态"),
           let v = d.first
        {
            snapshot.isLightOn = v != 0
        }
        if snapshot.capabilities.supportsShutdownDelay,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.shutdownDelay, label: "读休眠延时"),
           let sec = try? WITRNProtocol.readUInt16BE(d, at: 0)
        {
            snapshot.shutdownDelaySeconds = Int(sec)
        }
        if snapshot.capabilities.supportsGearDownMode,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.gearDownMode, label: "读按键减档"),
           let raw = d.first,
           let mode = GearDownMode(rawValue: raw)
        {
            snapshot.gearDownMode = mode
        }
        if snapshot.capabilities.supportsBleSn,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.bleNameSn, label: "读广播 SN")
        {
            if let explicit = try? WITRNProtocol.parseBleSn(d) {
                snapshot.isBleSnBroadcastOn = explicit
            } else if snapshot.isBleSnBroadcastOn == nil, let sn = snapshot.shortSerialNumber {
                snapshot.isBleSnBroadcastOn = snapshot.deviceName.contains(sn)
            }
        }
        publishSnapshot()
    }

    private func startSpeedNotifyWatcherIfSupported(generation: UInt64) {
        speedNotifyTask?.cancel()
        guard descriptors[GATTUUIDs.Characteristic.fanSpeed]?.properties.contains(.notify) == true else { return }
        speedNotifyTask = Task { [weak self] in
            guard let self else { return }
            let stream = await self.transport.notificationStream(characteristicUUID: GATTUUIDs.Characteristic.fanSpeed)
            try? await self.transport.setNotify(characteristicUUID: GATTUUIDs.Characteristic.fanSpeed, enabled: true, timeout: .seconds(2))
            for await data in stream {
                if Task.isCancelled { break }
                guard await self.scheduler.currentGeneration == generation else { break }
                if let speed = data.first {
                    await self.applyLiveSpeedNotification(min(100, Int(speed)))
                }
            }
        }
    }

    private func applyLiveSpeedNotification(_ speed: Int) {
        guard snapshot.speedPercent != speed else { return }
        snapshot.speedPercent = speed
        snapshot.lastUpdatedAt = Date()
        publishSnapshot()
    }

    private func queryFeeDeviceInfoGracefully() async -> (version: FirmwareVersion?, serialNumber: UInt32?) {
        guard descriptors[GATTUUIDs.Characteristic.dfuWrite] != nil,
              descriptors[GATTUUIDs.Characteristic.dfuNotify] != nil
        else { return (nil, nil) }

        do {
            let stream = await transport.notificationStream(characteristicUUID: GATTUUIDs.Characteristic.dfuNotify)
            try await transport.setNotify(characteristicUUID: GATTUUIDs.Characteristic.dfuNotify, enabled: true, timeout: defaultTimeout)
            defer {
                Task { try? await self.transport.setNotify(characteristicUUID: GATTUUIDs.Characteristic.dfuNotify, enabled: false, timeout: .seconds(1)) }
            }

            let version = await sendFeeQuery(
                command: FeeCommand.ctrlGetVersion,
                expectedDataType: FeeCommand.dataTypeVersion,
                stream: stream
            ).flatMap { FeeCommand.parseVersion(from: $0) }

            let sn = await sendFeeQuery(
                command: FeeCommand.ctrlGetSerialNumber,
                expectedDataType: FeeCommand.dataTypeSerialNumber,
                stream: stream
            ).flatMap { FeeCommand.parseSerialNumber(from: $0) }

            return (version, sn)
        } catch {
            await traceBuffer.record(direction: .lifecycle, characteristicUUID: "FEE0", summary: "FEE0 查询降级跳过", errorMessage: error.localizedDescription)
            return (nil, nil)
        }
    }

    private func sendFeeQuery(
        command: UInt8,
        expectedDataType: UInt8,
        stream: AsyncStream<Data>
    ) async -> Data? {
        guard let frame = try? FeeFrameCodec.pack(payload: FeeCommand.controlPayload(command, needAck: true), key: 0) else {
            return nil
        }

        let listenTask = Task<Data?, Never> {
            var codec = FeeFrameCodec()
            for await chunk in stream {
                if Task.isCancelled { return nil }
                for payload in codec.receive(chunk) {
                    if let first = payload.first, (first & 0x7F) == expectedDataType {
                        return payload
                    }
                }
            }
            return nil
        }

        let timeoutTask = Task {
            try? await Task.sleep(for: .seconds(2))
            listenTask.cancel()
        }

        do {
            try await tracedWrite(GATTUUIDs.Characteristic.dfuWrite, data: frame, withResponse: false, label: "FEE0 查询 0x\(String(format: "%02X", command))")
        } catch {
            try? await tracedWrite(GATTUUIDs.Characteristic.dfuWrite, data: frame, withResponse: true, label: "FEE0 查询(应答)")
        }

        let result = await listenTask.value
        timeoutTask.cancel()
        return result
    }

    private func startPollingLoop(generation: UInt64) {
        pollingTask?.cancel()
        fastSpeedTask?.cancel()

        // High-frequency preemptible single-read speed sampler when Natural Wind is active (~450ms cadence)
        fastSpeedTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, let self else { break }
                guard await self.scheduler.currentGeneration == generation else { break }
                if await self.pollingPaused { continue }
                guard await self.snapshot.isNaturalWindOn else { continue }
                _ = try? await self.scheduler.enqueue(priority: .poll, expectedGeneration: generation) {
                    await self.pollFastSpeedMicroStep()
                }
            }
        }

        // Regular background telemetry split into tiny preemptible micro-jobs (<= 2 reads each)
        // so user taps preempt within <= 140ms instead of waiting behind a 1.2s batch.
        pollingTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1600))
                guard !Task.isCancelled, let self else { break }
                guard await self.scheduler.currentGeneration == generation else { break }
                if await self.pollingPaused { continue }

                tick += 1
                _ = try? await self.scheduler.enqueue(priority: .poll, expectedGeneration: generation) {
                    await self.pollCoreControlMicroStep()
                }
                guard !Task.isCancelled, await self.scheduler.currentGeneration == generation else { break }

                _ = try? await self.scheduler.enqueue(priority: .poll, expectedGeneration: generation) {
                    await self.pollBatteryMotorMicroStep()
                }
                if tick % 3 == 0 {
                    guard !Task.isCancelled, await self.scheduler.currentGeneration == generation else { break }
                    _ = try? await self.scheduler.enqueue(priority: .poll, expectedGeneration: generation) {
                        await self.pollAuxControlMicroStep()
                    }
                }
                if tick % 6 == 0 {
                    guard !Task.isCancelled, await self.scheduler.currentGeneration == generation else { break }
                    _ = try? await self.scheduler.enqueue(priority: .poll, expectedGeneration: generation) {
                        try? await self.readSettingsGroup(publish: true)
                    }
                }
            }
        }
    }

    private func pollFastSpeedMicroStep() async {
        var changed = false
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.fanSpeed, label: "高频读风速"), let v = d.first {
            let pct = min(100, Int(v))
            if snapshot.speedPercent != pct {
                snapshot.speedPercent = pct
                changed = true
            }
        }
        if snapshot.capabilities.supportsMotorInfo,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.motorInfo, label: "高频读电机"),
           let motor = try? WITRNProtocol.parseMotorInfo(d)
        {
            if snapshot.motor != motor {
                snapshot.motor = motor
                changed = true
            }
        }
        if changed {
            snapshot.lastUpdatedAt = Date()
            publishSnapshot()
        }
    }

    private func pollCoreControlMicroStep() async {
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.powerGear, label: "读挡位"), let v = d.first {
            snapshot.gear = Int(v)
        }
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.fanSpeed, label: "读风速"), let v = d.first {
            snapshot.speedPercent = min(100, Int(v))
        }
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.natureWind, label: "读自然风开关"), let v = d.first {
            let wasOn = snapshot.isNaturalWindOn
            let isOn = v != 0
            snapshot.isNaturalWindOn = isOn
            if isOn && !wasOn {
                snapshot.naturalWindStartedAt = Date()
            } else if !isOn {
                snapshot.naturalWindStartedAt = nil
            }
        }
        snapshot.lastUpdatedAt = Date()
        publishSnapshot()
    }

    private func pollBatteryMotorMicroStep() async {
        if snapshot.capabilities.supportsBattery,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.batteryInfo, label: "读电池 FFD1"),
           let bat = try? WITRNProtocol.parseBatteryInfo(d)
        {
            snapshot.battery = bat
        }
        if snapshot.capabilities.supportsPowerStatus,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.powerStatus, label: "读端口 FFD2"),
           let ps = try? WITRNProtocol.parsePowerStatus(d)
        {
            snapshot.powerStatus = ps
        }
        if snapshot.capabilities.supportsMotorInfo,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.motorInfo, label: "读电机 FFD3"),
           let motor = try? WITRNProtocol.parseMotorInfo(d)
        {
            snapshot.motor = motor
            snapshot.isCompatMode = motor.isCompatMode
        }
        snapshot.lastUpdatedAt = Date()
        publishSnapshot()
    }

    private func pollAuxControlMicroStep() async {
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.timer, label: "读定时剩余"),
           let sec = try? WITRNProtocol.readUInt16BE(d, at: 0)
        {
            snapshot.timerRemainingSeconds = Int(sec)
        }
        if snapshot.capabilities.supportsReadTurbo,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.turboMode, label: "读 Turbo 开关"),
           let v = d.first
        {
            snapshot.isTurboOn = v != 0
        }
        if snapshot.isTurboOn,
           descriptors[GATTUUIDs.Characteristic.turboRemaining]?.properties.contains(.read) == true,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.turboRemaining, label: "读 Turbo 剩余"),
           let sec = try? WITRNProtocol.readUInt16BE(d, at: 0)
        {
            snapshot.turboRemainingSeconds = Int(sec)
        }
        if snapshot.capabilities.supportsPowerStatus,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.powerStatus, label: "读端口 FFD2"),
           let ps = try? WITRNProtocol.parsePowerStatus(d)
        {
            snapshot.powerStatus = ps
        }
        snapshot.lastUpdatedAt = Date()
        publishSnapshot()
    }

    private func readControlGroup(publish: Bool = true) async throws {
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.powerGear, label: "读挡位"), let v = d.first {
            snapshot.gear = Int(v)
        }
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.fanSpeed, label: "读风速"), let v = d.first {
            snapshot.speedPercent = min(100, Int(v))
        }
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.natureWind, label: "读自然风开关"), let v = d.first {
            let wasOn = snapshot.isNaturalWindOn
            let isOn = v != 0
            snapshot.isNaturalWindOn = isOn
            if isOn && !wasOn {
                snapshot.naturalWindStartedAt = Date()
            } else if !isOn {
                snapshot.naturalWindStartedAt = nil
            }
        }
        if let d = try? await tracedRead(GATTUUIDs.Characteristic.timer, label: "读定时剩余"),
           let sec = try? WITRNProtocol.readUInt16BE(d, at: 0)
        {
            snapshot.timerRemainingSeconds = Int(sec)
        }
        if snapshot.capabilities.supportsReadTurbo,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.turboMode, label: "读 Turbo 开关"),
           let v = d.first
        {
            snapshot.isTurboOn = v != 0
        }
        if descriptors[GATTUUIDs.Characteristic.turboRemaining]?.properties.contains(.read) == true,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.turboRemaining, label: "读 Turbo 剩余"),
           let sec = try? WITRNProtocol.readUInt16BE(d, at: 0)
        {
            snapshot.turboRemainingSeconds = Int(sec)
        }
        if descriptors[GATTUUIDs.Characteristic.lightControl]?.properties.contains(.read) == true,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.lightControl, label: "读灯光状态"),
           let v = d.first
        {
            snapshot.isLightOn = v != 0
        }
        if publish {
            snapshot.lastUpdatedAt = Date()
            publishSnapshot()
        }
    }

    private func readTelemetryGroup(publish: Bool = true) async throws {
        if snapshot.capabilities.supportsBattery,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.batteryInfo, label: "读电池 FFD1"),
           let bat = try? WITRNProtocol.parseBatteryInfo(d)
        {
            snapshot.battery = bat
        }
        if snapshot.capabilities.supportsPowerStatus,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.powerStatus, label: "读端口 FFD2"),
           let ps = try? WITRNProtocol.parsePowerStatus(d)
        {
            snapshot.powerStatus = ps
        }
        if snapshot.capabilities.supportsMotorInfo,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.motorInfo, label: "读电机 FFD3"),
           let motor = try? WITRNProtocol.parseMotorInfo(d)
        {
            snapshot.motor = motor
            snapshot.isCompatMode = motor.isCompatMode
        }
        if publish {
            snapshot.lastUpdatedAt = Date()
            publishSnapshot()
        }
    }

    private func readSettingsGroup(publish: Bool = true) async throws {
        if snapshot.capabilities.supportsShutdownDelay,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.shutdownDelay, label: "读休眠延时"),
           let sec = try? WITRNProtocol.readUInt16BE(d, at: 0)
        {
            snapshot.shutdownDelaySeconds = Int(sec)
        }
        if snapshot.capabilities.supportsGearDownMode,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.gearDownMode, label: "读按键减档"),
           let raw = d.first,
           let mode = GearDownMode(rawValue: raw)
        {
            snapshot.gearDownMode = mode
        }
        if snapshot.capabilities.supportsSpeedCalibration,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.speedCalibration, label: "读四档校准"),
           let parsed = try? WITRNProtocol.parseSpeedCalibration(d)
        {
            speedCalibRawLength = parsed.rawLength
            speedCalibFifthByte = d.count >= 5 ? d[d.startIndex + 4] : nil
            snapshot.speedCalibration = parsed.speeds
            snapshot.speedCalibrationRawByteCount = parsed.rawLength
            if let eco = parsed.ecoMode { snapshot.isEcoModeOn = eco }
        }
        if snapshot.capabilities.supportsBleSn,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.bleNameSn, label: "读广播 SN")
        {
            if let explicit = try? WITRNProtocol.parseBleSn(d) {
                snapshot.isBleSnBroadcastOn = explicit
            } else if snapshot.isBleSnBroadcastOn == nil, let sn = snapshot.shortSerialNumber {
                snapshot.isBleSnBroadcastOn = snapshot.deviceName.contains(sn)
            }
        }
        if snapshot.capabilities.supportsPowerConfig,
           let d = try? await tracedRead(GATTUUIDs.Characteristic.powerConfig, label: "读电源寄存器 FFD4"),
           let cfg = try? WITRNProtocol.parsePowerConfig(d)
        {
            snapshot.powerConfig = cfg
        }
        if publish {
            publishSnapshot()
        }
    }

    // MARK: - Helpers

    private func ensureConnected() throws {
        guard connectionState.isConnected else {
            throw FanBLEError.notConnected
        }
    }

    private func disableMutexModesIfNeeded() async throws {
        if snapshot.isTurboOn && snapshot.capabilities.supportsTurbo {
            try await writeWithRetry(GATTUUIDs.Characteristic.turboMode, data: Data([0x00]), withResponse: true, label: "退出 Turbo")
            snapshot.isTurboOn = false
            try? await Task.sleep(for: mutexSwitchDelay)
        }
        if snapshot.isNaturalWindOn && snapshot.capabilities.supportsNaturalWind {
            try await writeWithRetry(GATTUUIDs.Characteristic.natureWind, data: Data([0x00]), withResponse: true, label: "退出自然风")
            snapshot.isNaturalWindOn = false
            try? await Task.sleep(for: mutexSwitchDelay)
        }
    }

    private func writeWithRetry(
        _ uuid: String,
        data: Data,
        withResponse: Bool,
        label: String,
        retries: Int = 3
    ) async throws {
        var lastError: Error = FanBLEError.disconnected
        for attempt in 1...retries {
            do {
                try await tracedWrite(uuid, data: data, withResponse: withResponse, label: label)
                return
            } catch {
                lastError = error
                if case FanBLEError.notConnected = error { throw error }
                if case FanBLEError.disconnected = error { throw error }
                if case FanBLEError.mtuExceeded = error { throw error }
                if attempt < retries {
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        }
        throw lastError
    }

    private func tracedRead(_ uuid: String, label: String) async throws -> Data {
        let start = ContinuousClock.now
        do {
            let data = try await transport.readValue(characteristicUUID: uuid, timeout: defaultTimeout)
            let ms = start.duration(to: .now).milliseconds
            await traceBuffer.record(direction: .read, characteristicUUID: uuid, summary: label, hexPayload: data.hexString, durationMs: ms)
            return data
        } catch {
            let ms = start.duration(to: .now).milliseconds
            await traceBuffer.record(direction: .read, characteristicUUID: uuid, summary: label, durationMs: ms, errorMessage: error.localizedDescription)
            throw error
        }
    }

    private func tracedWrite(_ uuid: String, data: Data, withResponse: Bool, label: String) async throws {
        let start = ContinuousClock.now
        do {
            try await transport.writeValue(characteristicUUID: uuid, data: data, withResponse: withResponse, timeout: defaultTimeout)
            let ms = start.duration(to: .now).milliseconds
            await traceBuffer.record(direction: .write, characteristicUUID: uuid, summary: label, hexPayload: data.hexString, durationMs: ms)
        } catch {
            let ms = start.duration(to: .now).milliseconds
            await traceBuffer.record(direction: .write, characteristicUUID: uuid, summary: label, durationMs: ms, errorMessage: error.localizedDescription)
            throw error
        }
    }

    private func startDisconnectWatcher() {
        disconnectListenerTask?.cancel()
        disconnectListenerTask = Task { [weak self] in
            guard let self else { return }
            for await disconnectedId in self.transport.disconnectEventsStream {
                await self.handleUnexpectedDisconnect(deviceId: disconnectedId)
            }
        }
    }

    private func handleUnexpectedDisconnect(deviceId: UUID) async {
        pollingTask?.cancel()
        pollingTask = nil
        await speedCoalescer?.cancelAll()
        await scheduler.invalidateSession(error: FanBLEError.disconnected)
        descriptors.removeAll()

        if userInitiatedDisconnect {
            publishConnectionState(.disconnected)
            return
        }

        let target = activeDevice ?? DiscoveredFanDevice(id: deviceId, name: snapshot.deviceName, rssi: -60, isSimulated: transport.isSimulated)
        await traceBuffer.record(direction: .lifecycle, characteristicUUID: "SYS", summary: "连接意外断开，尝试自动重连")

        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            guard let self else { return }
            for attempt in 1...3 {
                if Task.isCancelled { return }
                await self.publishConnectionState(.reconnecting(attempt: attempt))
                try? await Task.sleep(for: .seconds(attempt * 2))
                if Task.isCancelled { return }
                do {
                    try await self.connect(to: target)
                    return
                } catch {
                    continue
                }
            }
            await self.publishConnectionState(.disconnected)
        }
    }

    private func registerSnapshotStream(_ cont: AsyncStream<FanSnapshot>.Continuation) {
        let id = UUID()
        cont.yield(snapshot)
        snapshotContinuations[id] = cont
        cont.onTermination = { [weak self] _ in
            Task { await self?.removeSnapshotStream(id) }
        }
    }

    private func removeSnapshotStream(_ id: UUID) {
        snapshotContinuations.removeValue(forKey: id)
    }

    private func registerConnectionStream(_ cont: AsyncStream<ConnectionState>.Continuation) {
        let id = UUID()
        cont.yield(connectionState)
        connectionContinuations[id] = cont
        cont.onTermination = { [weak self] _ in
            Task { await self?.removeConnectionStream(id) }
        }
    }

    private func removeConnectionStream(_ id: UUID) {
        connectionContinuations.removeValue(forKey: id)
    }

    private func publishSnapshot() {
        let current = snapshot
        for cont in snapshotContinuations.values {
            cont.yield(current)
        }
    }

    private func publishConnectionState(_ newState: ConnectionState) {
        connectionState = newState
        for cont in connectionContinuations.values {
            cont.yield(newState)
        }
    }
}

private final class WeakClientBox: @unchecked Sendable {
    weak var client: FanBLEClient?
}

private extension Duration {
    var milliseconds: Double {
        let c = components
        return Double(c.seconds) * 1000.0 + Double(c.attoseconds) / 1e15
    }
}
