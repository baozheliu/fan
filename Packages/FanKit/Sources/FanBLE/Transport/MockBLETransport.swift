import FanDomain
import Foundation

/// Byte-accurate simulated WITRN W96D V2.0 fan implementing `BLETransport`.
/// Exercises the exact same binary GATT codec, `FEE0` CRC-8 framer, scheduler, and state machine as real hardware.
public actor MockBLETransport: BLETransport {
    public nonisolated let isSimulated = true

    public static let defaultVirtualDeviceId = UUID(uuidString: "66FD0BE2-FC99-B875-0E57-A93BE7AFDD43")!

    public struct Configuration: Sendable {
        public var deviceName: String
        public var firmwareVersion: FirmwareVersion
        public var serialNumber: UInt32
        public var includeFeeService: Bool
        public var use5ByteSpeedCalib: Bool
        public var useCompatMotorFormat: Bool
        public var maxWriteLengthWithResponse: Int
        public var maxWriteLengthWithoutResponse: Int
        public var simulatedLatency: Duration
        public var natureWindStepInterval: Duration
        public var simulateCharging: Bool

        public init(
            deviceName: String = "W96D (虚拟演示)",
            firmwareVersion: FirmwareVersion = FirmwareVersion(major: 2, minor: 0),
            serialNumber: UInt32 = 100_001,
            includeFeeService: Bool = true,
            use5ByteSpeedCalib: Bool = true,
            useCompatMotorFormat: Bool = false,
            maxWriteLengthWithResponse: Int = 512,
            maxWriteLengthWithoutResponse: Int = 20,
            simulatedLatency: Duration = .milliseconds(8),
            natureWindStepInterval: Duration = .seconds(2),
            simulateCharging: Bool = false
        ) {
            self.deviceName = deviceName
            self.firmwareVersion = firmwareVersion
            self.serialNumber = serialNumber
            self.includeFeeService = includeFeeService
            self.use5ByteSpeedCalib = use5ByteSpeedCalib
            self.useCompatMotorFormat = useCompatMotorFormat
            self.maxWriteLengthWithResponse = maxWriteLengthWithResponse
            self.maxWriteLengthWithoutResponse = maxWriteLengthWithoutResponse
            self.simulatedLatency = simulatedLatency
            self.natureWindStepInterval = natureWindStepInterval
            self.simulateCharging = simulateCharging
        }
    }

    private let config: Configuration
    private var connected = false
    private var feeRxCodec = FeeFrameCodec()

    // Simulated hardware registers
    private var gear: UInt8 = 1
    private var speedPercent: UInt8 = 25
    private var timerSeconds: UInt16 = 0
    private var natureWindOn: UInt8 = 0
    private var shutdownDelaySeconds: UInt16 = 300
    private var gearDownMode: UInt8 = 0
    private var speedCalibration: [UInt8] = [25, 40, 60, 100]
    private var ecoMode: UInt8 = 0
    private var turboDurationSeconds: UInt16 = 199
    private var turboRemainingSeconds: UInt16 = 0
    private var turboOn: UInt8 = 0
    private var lightLevel: UInt8 = 1
    private var bleSnEnabled = false

    private var batteryVoltageMv: UInt16 = 3716
    private var batteryCapacityMwh: UInt32 = 17_200
    private var batteryRemainingMwh: UInt32 = 6_405
    private var natureCurve: [UInt8]
    private var savedNatureCurve: [UInt8]
    private var simulatedNatureStartedAt: ContinuousClock.Instant?

    // Telemetry/test observability hooks
    private var recordedWrites: [(uuid: String, data: Data)] = []
    private var failNextWriteCount: Int = 0

    // Streams
    private let adapterStreamPair: (stream: AsyncStream<BluetoothAdapterState>, cont: AsyncStream<BluetoothAdapterState>.Continuation)
    private let devicesStreamPair: (stream: AsyncStream<[DiscoveredFanDevice]>, cont: AsyncStream<[DiscoveredFanDevice]>.Continuation)
    private let disconnectStreamPair: (stream: AsyncStream<UUID>, cont: AsyncStream<UUID>.Continuation)
    private var notifyContinuations: [String: [UUID: AsyncStream<Data>.Continuation]] = [:]

    public nonisolated var adapterStateStream: AsyncStream<BluetoothAdapterState> { adapterStreamPair.stream }
    public nonisolated var discoveredDevicesStream: AsyncStream<[DiscoveredFanDevice]> { devicesStreamPair.stream }
    public nonisolated var disconnectEventsStream: AsyncStream<UUID> { disconnectStreamPair.stream }

    public init(configuration: Configuration = Configuration()) {
        self.config = configuration
        let defaultCurve = NaturalWindCurve.defaultBalanced.points.map { UInt8($0) }
        self.natureCurve = defaultCurve
        self.savedNatureCurve = defaultCurve

        var aCont: AsyncStream<BluetoothAdapterState>.Continuation!
        let aStream = AsyncStream<BluetoothAdapterState> { aCont = $0 }
        aCont.yield(.poweredOn)
        self.adapterStreamPair = (aStream, aCont)

        var dCont: AsyncStream<[DiscoveredFanDevice]>.Continuation!
        let dStream = AsyncStream<[DiscoveredFanDevice]> { dCont = $0 }
        self.devicesStreamPair = (dStream, dCont)

        var dcCont: AsyncStream<UUID>.Continuation!
        let dcStream = AsyncStream<UUID> { dcCont = $0 }
        self.disconnectStreamPair = (dcStream, dcCont)
    }

    // MARK: - Test Helpers

    public func writeHistory() -> [(uuid: String, data: Data)] {
        recordedWrites
    }

    public func clearWriteHistory() {
        recordedWrites.removeAll()
    }

    public func injectWriteFailures(count: Int) {
        failNextWriteCount = count
    }

    public func simulateUnexpectedDisconnect() {
        guard connected else { return }
        connected = false
        disconnectStreamPair.cont.yield(Self.defaultVirtualDeviceId)
    }

    public func currentSpeedCalibrationRaw() -> Data {
        config.use5ByteSpeedCalib ? Data(speedCalibration + [ecoMode]) : Data(speedCalibration)
    }

    // MARK: - BLETransport

    public func currentAdapterState() async -> BluetoothAdapterState {
        .poweredOn
    }

    public func startScan(serviceUUIDs: [String]) async throws {
        if config.simulatedLatency > .zero {
            try? await Task.sleep(for: config.simulatedLatency)
        }
        let dev = DiscoveredFanDevice(
            id: Self.defaultVirtualDeviceId,
            name: bleSnEnabled ? "W96D_\(config.serialNumber)" : config.deviceName,
            rssi: -52,
            isSimulated: true
        )
        devicesStreamPair.cont.yield([dev])
    }

    public func stopScan() async {}

    public func connect(deviceId: UUID, timeout: Duration) async throws -> DiscoveredFanDevice {
        if config.simulatedLatency > .zero {
            try? await Task.sleep(for: config.simulatedLatency)
        }
        connected = true
        feeRxCodec.reset()
        return DiscoveredFanDevice(
            id: Self.defaultVirtualDeviceId,
            name: bleSnEnabled ? "W96D_\(config.serialNumber)" : config.deviceName,
            rssi: -52,
            isSimulated: true
        )
    }

    public func disconnect() async {
        connected = false
    }

    public func discoverCharacteristics(serviceUUIDs: [String]) async throws -> [GATTCharacteristicDescriptor] {
        guard connected else { throw FanBLEError.notConnected }
        let rw: GATTCharacteristicProperties = [.read, .write, .writeWithoutResponse]
        let ro: GATTCharacteristicProperties = [.read]
        var list: [GATTCharacteristicDescriptor] = [
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.powerGear, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.timer, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.fanSpeed, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.natureWind, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.shutdownDelay, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.gearDownMode, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.speedCalibration, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.turboTime, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.lightControl, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.turboRemaining, properties: ro),
            .init(serviceUUID: GATTUUIDs.Service.main, uuid: GATTUUIDs.Characteristic.turboMode, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.natureWind, uuid: GATTUUIDs.Characteristic.natureWindCount, properties: ro),
            .init(serviceUUID: GATTUUIDs.Service.natureWind, uuid: GATTUUIDs.Characteristic.natureWindTime, properties: ro),
            .init(serviceUUID: GATTUUIDs.Service.natureWind, uuid: GATTUUIDs.Characteristic.natureWindCurve, properties: [.read, .write]),
            .init(serviceUUID: GATTUUIDs.Service.natureWind, uuid: GATTUUIDs.Characteristic.natureWindCtrl, properties: [.write]),
            .init(serviceUUID: GATTUUIDs.Service.power, uuid: GATTUUIDs.Characteristic.batteryInfo, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.power, uuid: GATTUUIDs.Characteristic.powerStatus, properties: rw),
            .init(serviceUUID: GATTUUIDs.Service.power, uuid: GATTUUIDs.Characteristic.motorInfo, properties: ro),
            .init(serviceUUID: GATTUUIDs.Service.power, uuid: GATTUUIDs.Characteristic.powerConfig, properties: ro),
            .init(serviceUUID: GATTUUIDs.Service.bleConfig, uuid: GATTUUIDs.Characteristic.bleNameSn, properties: rw),
        ]
        if config.includeFeeService {
            list.append(.init(serviceUUID: GATTUUIDs.Service.dfu, uuid: GATTUUIDs.Characteristic.dfuWrite, properties: [.write, .writeWithoutResponse]))
            list.append(.init(serviceUUID: GATTUUIDs.Service.dfu, uuid: GATTUUIDs.Characteristic.dfuNotify, properties: [.notify]))
        }
        return list
    }

    public func readValue(characteristicUUID: String, timeout: Duration) async throws -> Data {
        guard connected else { throw FanBLEError.notConnected }
        if config.simulatedLatency > .zero {
            try? await Task.sleep(for: config.simulatedLatency)
        }
        let uuid = characteristicUUID.uppercased()

        switch uuid {
        case GATTUUIDs.Characteristic.powerGear:
            return Data([gear])
        case GATTUUIDs.Characteristic.timer:
            return WITRNProtocol.packUInt16BE(Int(timerSeconds))
        case GATTUUIDs.Characteristic.fanSpeed:
            if natureWindOn == 1 && !natureCurve.isEmpty {
                let idx = currentSimulatedNatureIndex()
                let liveVal = natureCurve[idx]
                speedPercent = liveVal
                return Data([liveVal])
            }
            return Data([speedPercent])
        case GATTUUIDs.Characteristic.natureWind:
            return Data([natureWindOn])
        case GATTUUIDs.Characteristic.shutdownDelay:
            return WITRNProtocol.packUInt16BE(Int(shutdownDelaySeconds))
        case GATTUUIDs.Characteristic.gearDownMode:
            return Data([gearDownMode])
        case GATTUUIDs.Characteristic.speedCalibration:
            return currentSpeedCalibrationRaw()
        case GATTUUIDs.Characteristic.turboTime:
            if config.firmwareVersion >= FirmwareVersion(major: 1, minor: 5) {
                return WITRNProtocol.packUInt16BE(Int(turboDurationSeconds))
            }
            return Data([UInt8(min(199, Int(turboDurationSeconds)))])
        case GATTUUIDs.Characteristic.lightControl:
            return Data([lightLevel])
        case GATTUUIDs.Characteristic.turboRemaining:
            if turboOn == 1 && turboRemainingSeconds > 0 {
                turboRemainingSeconds -= 1
                if turboRemainingSeconds == 0 { turboOn = 0 }
            }
            return WITRNProtocol.packUInt16BE(Int(turboRemainingSeconds))
        case GATTUUIDs.Characteristic.turboMode:
            return Data([turboOn])
        case GATTUUIDs.Characteristic.natureWindCount:
            return Data([UInt8(min(255, natureCurve.count))])
        case GATTUUIDs.Characteristic.natureWindTime:
            return WITRNProtocol.packUInt32BE(256)
        case GATTUUIDs.Characteristic.natureWindCurve:
            return Data(natureCurve)
        case GATTUUIDs.Characteristic.bleNameSn:
            return Data("BLE_SN=\(bleSnEnabled ? 1 : 0),".utf8)
        case GATTUUIDs.Characteristic.batteryInfo:
            return buildBatteryData()
        case GATTUUIDs.Characteristic.powerStatus:
            return buildPowerStatusData()
        case GATTUUIDs.Characteristic.motorInfo:
            return buildMotorInfoData()
        case GATTUUIDs.Characteristic.powerConfig:
            return buildPowerConfigData()
        default:
            throw FanBLEError.characteristicMissing(GATTUUIDs.shortLabel(for: uuid))
        }
    }

    public func writeValue(
        characteristicUUID: String,
        data: Data,
        withResponse: Bool,
        timeout: Duration
    ) async throws {
        guard connected else { throw FanBLEError.notConnected }
        let maxLen = withResponse ? config.maxWriteLengthWithResponse : config.maxWriteLengthWithoutResponse
        if data.count > maxLen {
            throw FanBLEError.mtuExceeded(required: data.count, maxSupported: maxLen)
        }
        if config.simulatedLatency > .zero {
            try? await Task.sleep(for: config.simulatedLatency)
        }
        if failNextWriteCount > 0 {
            failNextWriteCount -= 1
            throw FanBLEError.protocolError("模拟写入丢包")
        }

        let uuid = characteristicUUID.uppercased()
        recordedWrites.append((uuid: uuid, data: data))

        switch uuid {
        case GATTUUIDs.Characteristic.powerGear:
            let g = data.first ?? 0
            gear = g
            if g == 0 {
                speedPercent = 0
                turboOn = 0
                natureWindOn = 0
            } else if Int(g) >= 1 && Int(g) <= 4 {
                speedPercent = speedCalibration[Int(g) - 1]
            }
        case GATTUUIDs.Characteristic.timer:
            if data.count >= 2 {
                timerSeconds = try WITRNProtocol.readUInt16BE(data, at: 0)
            }
        case GATTUUIDs.Characteristic.fanSpeed:
            let pct = min(100, data.first ?? 0)
            speedPercent = pct
            if pct == 0 { gear = 0 }
        case GATTUUIDs.Characteristic.natureWind:
            natureWindOn = (data.first ?? 0) != 0 ? 1 : 0
            if natureWindOn == 1 {
                simulatedNatureStartedAt = .now
                if let first = natureCurve.first {
                    speedPercent = first
                }
            } else {
                simulatedNatureStartedAt = nil
            }
        case GATTUUIDs.Characteristic.shutdownDelay:
            if data.count >= 2 {
                shutdownDelaySeconds = try WITRNProtocol.readUInt16BE(data, at: 0)
            }
        case GATTUUIDs.Characteristic.gearDownMode:
            gearDownMode = (data.first ?? 0) != 0 ? 1 : 0
        case GATTUUIDs.Characteristic.speedCalibration:
            guard data.count >= 4 else { throw FanBLEError.protocolError("FFF7 写入长度不足") }
            speedCalibration = Array(data.prefix(4))
            if data.count >= 5 {
                ecoMode = data[data.startIndex + 4] != 0 ? 1 : 0
            }
        case GATTUUIDs.Characteristic.turboTime:
            if data.count == 1 {
                let v = UInt16(data[data.startIndex])
                turboDurationSeconds = v == 0 ? 199 : v
            } else if data.count >= 2 {
                let v = try WITRNProtocol.readUInt16BE(data, at: 0)
                turboDurationSeconds = v == 0 ? 199 : v
            }
        case GATTUUIDs.Characteristic.lightControl:
            lightLevel = data.first ?? 0
        case GATTUUIDs.Characteristic.turboMode:
            turboOn = (data.first ?? 0) != 0 ? 1 : 0
            if turboOn == 1 {
                turboRemainingSeconds = turboDurationSeconds == 0 ? 199 : turboDurationSeconds
                speedPercent = 100
            } else {
                turboRemainingSeconds = 0
            }
        case GATTUUIDs.Characteristic.natureWindCurve:
            if data.count == 128 {
                natureCurve = Array(data)
            } else {
                throw FanBLEError.protocolError("FFE3 需写入 128 字节")
            }
        case GATTUUIDs.Characteristic.natureWindCtrl:
            let op = data.first ?? 0
            if op == 1 {
                savedNatureCurve = natureCurve
            } else if op == 2 {
                let def = NaturalWindCurve.defaultBalanced.points.map { UInt8($0) }
                natureCurve = def
                savedNatureCurve = def
            }
        case GATTUUIDs.Characteristic.batteryInfo:
            let cmd = String(decoding: data, as: UTF8.self)
            if cmd.hasPrefix("BAT_CAP=") {
                let digits = cmd.dropFirst("BAT_CAP=".count).prefix { $0.isNumber }
                if let mwh = UInt32(digits) {
                    batteryCapacityMwh = mwh
                    batteryRemainingMwh = min(batteryRemainingMwh, mwh)
                }
            } else if cmd.hasPrefix("BAT_CLR=") {
                batteryRemainingMwh = UInt32(Double(batteryCapacityMwh) * 0.372)
            }
        case GATTUUIDs.Characteristic.bleNameSn:
            let cmd = String(decoding: data, as: UTF8.self)
            if cmd.contains("BLE_SN=1") { bleSnEnabled = true }
            if cmd.contains("BLE_SN=0") { bleSnEnabled = false }
        case GATTUUIDs.Characteristic.dfuWrite:
            handleFeeWrite(data)
        default:
            break
        }
    }

    public func setNotify(characteristicUUID: String, enabled: Bool, timeout: Duration) async throws {
        guard connected else { throw FanBLEError.notConnected }
    }

    public func notificationStream(characteristicUUID: String) async -> AsyncStream<Data> {
        let key = characteristicUUID.uppercased()
        let token = UUID()
        return AsyncStream { cont in
            self.notifyContinuations[key, default: [:]][token] = cont
            cont.onTermination = { [weak self] _ in
                Task { await self?.removeNotifySubscriber(key: key, token: token) }
            }
        }
    }

    public func maximumWriteLength(withResponse: Bool) async -> Int {
        withResponse ? config.maxWriteLengthWithResponse : config.maxWriteLengthWithoutResponse
    }

    // MARK: - Private Simulation Builders

    private func currentSimulatedNatureIndex() -> Int {
        guard !natureCurve.isEmpty else { return 0 }
        guard let started = simulatedNatureStartedAt else { return 0 }
        let elapsed = started.duration(to: .now)
        let stepSec = max(0.05, Double(config.natureWindStepInterval.components.seconds) + Double(config.natureWindStepInterval.components.attoseconds) / 1e18)
        let elapsedSec = max(0, Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
        return Int(elapsedSec / stepSec) % natureCurve.count
    }

    private func removeNotifySubscriber(key: String, token: UUID) {
        notifyContinuations[key]?.removeValue(forKey: token)
    }

    private func handleFeeWrite(_ data: Data) {
        let payloads = feeRxCodec.receive(data)
        for payload in payloads {
            guard let first = payload.first else { continue }
            let cmd = first & 0x7F
            let responsePayload: Data?
            switch cmd {
            case FeeCommand.ctrlGetVersion:
                responsePayload = FeeCommand.buildVersionResponse(version: config.firmwareVersion)
            case FeeCommand.ctrlGetSerialNumber:
                responsePayload = FeeCommand.buildSerialNumberResponse(sn: config.serialNumber)
            default:
                responsePayload = nil
            }

            if let responsePayload, let frame = try? FeeFrameCodec.pack(payload: responsePayload, key: 0) {
                let notifyKey = GATTUUIDs.Characteristic.dfuNotify
                for cont in (notifyContinuations[notifyKey] ?? [:]).values {
                    cont.yield(frame)
                }
            }
        }
    }

    private func effectiveMotorLoad() -> (currentMa: Int, motorVoltageMv: Int) {
        if gear == 0 && speedPercent == 0 && turboOn == 0 && natureWindOn == 0 {
            return (0, 0)
        }
        if turboOn == 1 {
            return (1680, 7200)
        }
        let pct = Double(max(10, Int(speedPercent))) / 100.0
        let ecoFactor = ecoMode == 1 ? 0.82 : 1.0
        let current = Int((180.0 + pct * 980.0) * ecoFactor)
        let voltage = Int((4100.0 + pct * 2200.0) * (ecoMode == 1 ? 0.90 : 1.0))
        return (current, voltage)
    }

    private func buildBatteryData() -> Data {
        let load = effectiveMotorLoad()
        // Physically consistent boost-converter power conservation:
        // P_bat = P_motor / efficiency (88%) + MCU quiescent (~15 mA), or charging current when plugged in.
        let batCurrent: Int16 = {
            if config.simulateCharging {
                return Int16(1850) // ~6.87 W charging into cell at 3.716 V
            }
            guard load.currentMa > 0, batteryVoltageMv > 0 else { return 15 }
            let motorPowerMw = Double(load.motorVoltageMv) * Double(load.currentMa) / 1000.0
            let requiredBatMw = motorPowerMw / 0.88
            let currentMa = Int((requiredBatMw * 1000.0 / Double(batteryVoltageMv)).rounded()) + 15
            return Int16(clamping: currentMa)
        }()
        var d = Data()
        d.append(WITRNProtocol.packUInt16BE(Int(batteryVoltageMv))) // 0..1
        d.append(WITRNProtocol.packUInt16BE(Int(UInt16(bitPattern: batCurrent)))) // 2..3
        d.append(WITRNProtocol.packUInt32BE(batteryCapacityMwh)) // 4..7
        d.append(WITRNProtocol.packUInt32BE(12_800)) // 8..11 charged
        d.append(WITRNProtocol.packUInt32BE(6_395)) // 12..15 discharged
        d.append(WITRNProtocol.packUInt32BE(batteryRemainingMwh)) // 16..19 remaining
        d.append(WITRNProtocol.packUInt16BE(29)) // 20..21 tempC
        d.append(WITRNProtocol.packUInt32BE(3_200)) // 22..25 chgTime
        d.append(WITRNProtocol.packUInt32BE(4_900)) // 26..29 dchgTime
        // V2.0 38-byte trailing extension simulation (8 extra bytes)
        d.append(contentsOf: [0x0E, 0x84, 0x0B, 0xB8, 0x00, 0x00, 0x00, 0x00])
        return d
    }

    private func buildPowerStatusData() -> Data {
        if config.simulateCharging {
            var d = Data()
            d.append(WITRNProtocol.packUInt32BE(9_040)) // 9.04 V PD charging
            d.append(WITRNProtocol.packUInt16BE(1_100)) // 1100 mA -> ~9.94 W port input
            d.append(0x01) // powC
            d.append(0x01) // powSta: 1=charging
            d.append(contentsOf: [0x00, 0x00]) // USB-C switches enabled
            return d
        }
        let running = gear > 0 || speedPercent > 0 || turboOn == 1 || natureWindOn == 1
        var d = Data()
        d.append(WITRNProtocol.packUInt32BE(0)) // VBUS 0 mV
        d.append(Data([0x7F, 0xFF])) // VBUS not connected sentinel
        d.append(0x01) // powC
        d.append(running ? 0x02 : 0x00) // powSta: 2=discharging, 0=idle
        d.append(contentsOf: [0x00, 0x00]) // USB-C switches enabled
        return d
    }

    private func buildMotorInfoData() -> Data {
        let load = effectiveMotorLoad()
        var d = Data()
        d.append(WITRNProtocol.packUInt16BE(load.currentMa))
        if config.useCompatMotorFormat {
            return d
        }
        d.append(0x00) // not blocked
        d.append(WITRNProtocol.packUInt16BE(load.motorVoltageMv))
        return d
    }

    private func buildPowerConfigData() -> Data {
        Data([
            37, 2, 0, 0, // powLevel, ver, sink, src
            0x00, 0x1E, // coreTempC = 30
            0x00, 0x00, 0x00, 0x00, // 1A, 1C, 1D, 1E
            0x00, 0x00, 0x00, // reserved
            0x00, 0x00, 0x00, // 2A, 2B, 2C
        ])
    }
}
