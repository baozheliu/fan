import Foundation

public enum FanBLEError: LocalizedError, Sendable, Equatable {
    case bluetoothUnavailable(String)
    case deviceNotFound
    case notConnected
    case disconnected
    case characteristicMissing(String)
    case operationUnsupported(String)
    case timeout(String)
    case mtuExceeded(required: Int, maxSupported: Int)
    case invalidParameter(String)
    case protocolError(String)
    case verificationMismatch(expected: String, actual: String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .bluetoothUnavailable(let reason): return reason
        case .deviceNotFound: return "未找到目标风扇设备"
        case .notConnected: return "尚未连接风扇设备"
        case .disconnected: return "蓝牙连接已断开"
        case .characteristicMissing(let uuid): return "设备未提供特征 \(uuid)"
        case .operationUnsupported(let detail): return "当前固件不支持该操作：\(detail)"
        case .timeout(let op): return "操作超时：\(op)"
        case .mtuExceeded(let required, let maxSupported):
            return "写入长度 \(required)B 超过当前链路最大允许长度 \(maxSupported)B"
        case .invalidParameter(let msg): return msg
        case .protocolError(let msg): return "协议解析错误：\(msg)"
        case .verificationMismatch(let expected, let actual):
            return "设备回读核对不一致（期望 \(expected)，实际 \(actual)）"
        case .cancelled: return "操作已取消"
        }
    }
}

public struct GATTCharacteristicProperties: OptionSet, Sendable, Equatable, Hashable {
    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let read = GATTCharacteristicProperties(rawValue: 1 << 0)
    public static let write = GATTCharacteristicProperties(rawValue: 1 << 1)
    public static let writeWithoutResponse = GATTCharacteristicProperties(rawValue: 1 << 2)
    public static let notify = GATTCharacteristicProperties(rawValue: 1 << 3)
    public static let indicate = GATTCharacteristicProperties(rawValue: 1 << 4)

    public var summary: String {
        var parts: [String] = []
        if contains(.read) { parts.append("R") }
        if contains(.write) { parts.append("W") }
        if contains(.writeWithoutResponse) { parts.append("WNR") }
        if contains(.notify) { parts.append("N") }
        if contains(.indicate) { parts.append("I") }
        return parts.isEmpty ? "-" : parts.joined(separator: "/")
    }
}

public struct GATTCharacteristicDescriptor: Sendable, Equatable {
    public let serviceUUID: String
    public let uuid: String
    public let properties: GATTCharacteristicProperties

    public init(serviceUUID: String, uuid: String, properties: GATTCharacteristicProperties) {
        self.serviceUUID = serviceUUID.uppercased()
        self.uuid = uuid.uppercased()
        self.properties = properties
    }
}

/// Low-level BLE transport abstraction implemented by both `CoreBluetoothTransport` and `MockBLETransport`.
public protocol BLETransport: Sendable {
    var isSimulated: Bool { get }
    var adapterStateStream: AsyncStream<BluetoothAdapterState> { get }
    var discoveredDevicesStream: AsyncStream<[DiscoveredFanDevice]> { get }
    var disconnectEventsStream: AsyncStream<UUID> { get }

    func currentAdapterState() async -> BluetoothAdapterState
    func startScan(serviceUUIDs: [String]) async throws
    func stopScan() async

    func connect(deviceId: UUID, timeout: Duration) async throws -> DiscoveredFanDevice
    func disconnect() async
    func discoverCharacteristics(serviceUUIDs: [String]) async throws -> [GATTCharacteristicDescriptor]

    func readValue(characteristicUUID: String, timeout: Duration) async throws -> Data
    func writeValue(
        characteristicUUID: String,
        data: Data,
        withResponse: Bool,
        timeout: Duration
    ) async throws
    func setNotify(characteristicUUID: String, enabled: Bool, timeout: Duration) async throws
    func notificationStream(characteristicUUID: String) async -> AsyncStream<Data>
    func maximumWriteLength(withResponse: Bool) async -> Int
}

/// High-level fan session client consumed by the UI feature layer.
public protocol FanDeviceClient: Sendable {
    var snapshots: AsyncStream<FanSnapshot> { get }
    var connectionStates: AsyncStream<ConnectionState> { get }
    var adapterStates: AsyncStream<BluetoothAdapterState> { get }
    var discoveredDevices: AsyncStream<[DiscoveredFanDevice]> { get }
    var traces: AsyncStream<[BLETraceEntry]> { get }

    func startScanning() async throws
    func stopScanning() async
    func connect(to device: DiscoveredFanDevice) async throws
    func reconnectLastDevice(id: UUID) async throws
    func disconnect(userInitiated: Bool) async

    func refreshAll() async throws
    func setGear(_ gear: Int) async throws
    func setSpeed(_ percent: Int, commitImmediately: Bool) async throws
    func setNaturalWind(_ enabled: Bool) async throws
    func setTurbo(_ enabled: Bool) async throws
    func setTurboDuration(_ seconds: Int) async throws
    func setTimerSeconds(_ seconds: Int) async throws
    func setLight(_ on: Bool) async throws
    func setGearDownMode(_ mode: GearDownMode) async throws
    func setShutdownDelay(_ seconds: Int) async throws
    func setSpeedCalibration(_ speeds: [Int], ecoMode: Bool?) async throws
    func setEcoMode(_ enabled: Bool) async throws
    func setBatteryCapacityMwh(_ mwh: Int) async throws
    func clearBatteryStats() async throws
    func setBleSnBroadcast(_ enabled: Bool) async throws
    func readNaturalWindCurve() async throws -> NaturalWindCurve
    func writeNaturalWindCurve(_ curve: NaturalWindCurve, persistToFlash: Bool) async throws
    func persistNaturalWindCurveToFlash() async throws
    func restoreDefaultNaturalWindCurve() async throws -> NaturalWindCurve
    func dumpAllCharacteristics() async -> [CharacteristicDump]
    func setPollingPaused(_ paused: Bool) async
}

public protocol CurveRepositoryProtocol: Sendable {
    func fetchAll() async throws -> [SavedWindCurve]
    func save(_ curve: SavedWindCurve) async throws
    func delete(id: UUID) async throws
}

public protocol PreferencesStoreProtocol: Sendable {
    func loadDashboardMetrics() -> [DashboardMetricKind]
    func saveDashboardMetrics(_ metrics: [DashboardMetricKind])
    func loadControlTiles() -> [ControlTileKind]
    func saveControlTiles(_ tiles: [ControlTileKind])
    func loadLastConnectedDeviceId() -> UUID?
    func saveLastConnectedDeviceId(_ id: UUID?)
    func loadLastConnectedDeviceName() -> String?
    func saveLastConnectedDeviceName(_ name: String?)
}

public extension PreferencesStoreProtocol {
    func loadControlTiles() -> [ControlTileKind] { ControlTileKind.defaultOrder }
    func saveControlTiles(_ tiles: [ControlTileKind]) {}
}
