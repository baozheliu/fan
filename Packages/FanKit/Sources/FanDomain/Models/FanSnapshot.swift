import Foundation

public enum BluetoothAdapterState: Sendable, Equatable {
    case unknown
    case resetting
    case unsupported
    case unauthorized
    case poweredOff
    case poweredOn

    public var statusMessage: String {
        switch self {
        case .unknown: "正在初始化蓝牙…"
        case .resetting: "系统蓝牙重置中…"
        case .unsupported: "当前环境不支持蓝牙（可使用虚拟风扇模式）"
        case .unauthorized: "未获得蓝牙权限，请前往系统设置开启"
        case .poweredOff: "蓝牙已关闭，请在控制中心或设置中打开蓝牙"
        case .poweredOn: "蓝牙就绪"
        }
    }
}

public enum ConnectionState: Sendable, Equatable {
    case disconnected
    case scanning
    case connecting(deviceName: String, stage: String = "正在建立蓝牙连接…")
    case connected
    case reconnecting(attempt: Int)
    case failed(String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var isConnecting: Bool {
        if case .connecting = self { return true }
        return false
    }
}

public struct DiscoveredFanDevice: Sendable, Equatable, Identifiable, Hashable {
    public let id: UUID
    public let name: String
    public let rssi: Int
    public let isSimulated: Bool

    public init(id: UUID, name: String, rssi: Int, isSimulated: Bool = false) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.isSimulated = isSimulated
    }
}

public enum GearDownMode: UInt8, Sendable, Equatable, CaseIterable, Codable {
    case stepDown = 0
    case directOff = 1

    public var displayName: String {
        switch self {
        case .stepDown: "逐级减挡"
        case .directOff: "直接关闭"
        }
    }
}

/// Complete, immutable domain snapshot of a connected WITRN smart fan.
public struct FanSnapshot: Sendable, Equatable {
    public var deviceId: UUID?
    public var deviceName: String
    public var isSimulated: Bool
    public var firmwareVersion: FirmwareVersion?
    public var serialNumber: UInt32?
    public var isCompatMode: Bool
    public var capabilities: DeviceCapabilities

    // Control state
    public var gear: Int
    public var speedPercent: Int
    public var isNaturalWindOn: Bool
    public var isTurboOn: Bool
    public var turboDurationSeconds: Int
    public var turboRemainingSeconds: Int
    public var timerRemainingSeconds: Int
    /// `true` = normal light on; `false` = light off / night mode enabled.
    public var isLightOn: Bool
    public var gearDownMode: GearDownMode
    public var shutdownDelaySeconds: Int
    public var speedCalibration: [Int]
    public var speedCalibrationRawByteCount: Int
    public var isEcoModeOn: Bool
    public var isBleSnBroadcastOn: Bool?

    // Telemetry
    public var battery: BatteryTelemetry?
    public var powerStatus: PowerPortStatus?
    public var motor: MotorTelemetry?
    public var powerConfig: PowerConfigSnapshot?

    // Natural wind curve currently loaded on the device
    public var deviceCurve: NaturalWindCurve?
    public var naturalWindRawCount: Int?
    public var naturalWindRawTime: UInt32?
    public var naturalWindStartedAt: Date?

    public var lastUpdatedAt: Date?

    public init(
        deviceId: UUID? = nil,
        deviceName: String = "未连接",
        isSimulated: Bool = false,
        firmwareVersion: FirmwareVersion? = nil,
        serialNumber: UInt32? = nil,
        isCompatMode: Bool = false,
        capabilities: DeviceCapabilities = DeviceCapabilities(),
        gear: Int = 0,
        speedPercent: Int = 0,
        isNaturalWindOn: Bool = false,
        isTurboOn: Bool = false,
        turboDurationSeconds: Int = 199,
        turboRemainingSeconds: Int = 0,
        timerRemainingSeconds: Int = 0,
        isLightOn: Bool = true,
        gearDownMode: GearDownMode = .stepDown,
        shutdownDelaySeconds: Int = 300,
        speedCalibration: [Int] = [25, 40, 60, 100],
        speedCalibrationRawByteCount: Int = 4,
        isEcoModeOn: Bool = false,
        isBleSnBroadcastOn: Bool? = nil,
        battery: BatteryTelemetry? = nil,
        powerStatus: PowerPortStatus? = nil,
        motor: MotorTelemetry? = nil,
        powerConfig: PowerConfigSnapshot? = nil,
        deviceCurve: NaturalWindCurve? = nil,
        naturalWindRawCount: Int? = nil,
        naturalWindRawTime: UInt32? = nil,
        naturalWindStartedAt: Date? = nil,
        lastUpdatedAt: Date? = nil
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.isSimulated = isSimulated
        self.firmwareVersion = firmwareVersion
        self.serialNumber = serialNumber
        self.isCompatMode = isCompatMode
        self.capabilities = capabilities
        self.gear = gear
        self.speedPercent = speedPercent
        self.isNaturalWindOn = isNaturalWindOn
        self.isTurboOn = isTurboOn
        self.turboDurationSeconds = turboDurationSeconds
        self.turboRemainingSeconds = turboRemainingSeconds
        self.timerRemainingSeconds = timerRemainingSeconds
        self.isLightOn = isLightOn
        self.gearDownMode = gearDownMode
        self.shutdownDelaySeconds = shutdownDelaySeconds
        self.speedCalibration = speedCalibration
        self.speedCalibrationRawByteCount = speedCalibrationRawByteCount
        self.isEcoModeOn = isEcoModeOn
        self.isBleSnBroadcastOn = isBleSnBroadcastOn
        self.battery = battery
        self.powerStatus = powerStatus
        self.motor = motor
        self.powerConfig = powerConfig
        self.deviceCurve = deviceCurve
        self.naturalWindRawCount = naturalWindRawCount
        self.naturalWindRawTime = naturalWindRawTime
        self.naturalWindStartedAt = naturalWindStartedAt
        self.lastUpdatedAt = lastUpdatedAt
    }

    public var shortSerialNumber: String? {
        guard let serialNumber else { return nil }
        return String(serialNumber)
    }

    /// Best available battery percentage: device reported -> voltage curve estimate.
    public var effectiveBatteryPercent: (percent: Double, sourceLabel: String)? {
        guard let battery else { return nil }
        if let reported = battery.reportedPercent {
            return (reported, "来自机身电量统计")
        }
        let estimated = BatteryEstimator.estimatePercent(voltageMv: battery.voltageMv)
        return (estimated, "按电池电压估算")
    }

    public var speedFeelLabel: String {
        switch speedPercent {
        case 0: "已暂停"
        case 1...25: "微风"
        case 26...50: "柔风"
        case 51...78: "清风"
        default: "强风"
        }
    }

    public var gearDisplayLabel: String {
        if isTurboOn { return "Turbo" }
        if isNaturalWindOn { return "自然风" }
        return gear == 0 ? "关" : "\(gear)档"
    }

    /// The gear (`0...4`) that accurately matches the current real motor speed, or `nil`
    /// when running in Turbo/Natural Wind or at a custom stepless speed between gears.
    /// Prevents the UI gear strip from highlighting a stale gear whose speed disagrees with the dial.
    public var matchedActiveGear: Int? {
        if isTurboOn || isNaturalWindOn { return nil }
        if speedPercent == 0 { return 0 }
        if gear >= 1, gear <= speedCalibration.count, speedCalibration[gear - 1] == speedPercent {
            return gear
        }
        if let matchIndex = speedCalibration.firstIndex(of: speedPercent) {
            return matchIndex + 1
        }
        return nil
    }

    public func formattedMetric(_ kind: DashboardMetricKind) -> (title: String, value: String) {
        switch kind {
        case .pwm:
            return ("当前风速", "\(speedPercent)%")
        case .timerRemaining:
            return ("定时关机", timerRemainingSeconds > 0 ? Self.formatDurationShort(timerRemainingSeconds) : "未开启")
        case .batteryPercent:
            if let eff = effectiveBatteryPercent {
                return ("剩余电量", String(format: "%.0f%%", eff.percent))
            }
            return ("剩余电量", "--")
        case .batteryVoltage:
            if let b = battery {
                return ("电池电压", String(format: "%.2f V", b.voltageV))
            }
            return ("电池电压", "--")
        case .batteryCurrent:
            let label: String
            switch powerStatus?.chargeState {
            case .charging: label = "充电电流"
            case .discharging: label = "实时电流"
            default: label = speedPercent > 0 ? "实时电流" : "待机电流"
            }
            if let b = battery {
                return (label, "\(b.absoluteCurrentMa) mA")
            }
            return (label, "--")
        case .batteryPower:
            let label: String
            switch powerStatus?.chargeState {
            case .charging: label = "充电功率"
            case .discharging: label = "当前功耗"
            default: label = speedPercent > 0 ? "当前功耗" : "待机功耗"
            }
            if let b = battery {
                return (label, String(format: "%.2f W", b.powerW))
            }
            return (label, "--")
        case .chargeState:
            return ("电源状态", powerStatus?.chargeState.displayName ?? "--")
        case .vbusVoltage:
            if let p = powerStatus {
                return ("接口电压", String(format: "%.2f V", p.vbusV))
            }
            return ("接口电压", "--")
        case .motorCurrent:
            if let m = motor {
                return ("电机电流", "\(m.currentMa) mA")
            }
            return ("电机电流", "--")
        case .motorVoltage:
            if let v = motor?.voltageV {
                return ("电机电压", String(format: "%.2f V", v))
            }
            return ("电机电压", "--")
        }
    }

    public static func formatDurationShort(_ seconds: Int) -> String {
        guard seconds > 0 else { return "0秒" }
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return m > 0 ? "\(h)h \(m)m" : "\(h)h"
        }
        if m > 0 {
            return s > 0 ? "\(m)m \(s)s" : "\(m)min"
        }
        return "\(s)s"
    }
}

public enum BLETraceDirection: String, Sendable, Codable {
    case read = "READ"
    case write = "WRITE"
    case notify = "NOTIFY"
    case lifecycle = "SYS"
}

public struct BLETraceEntry: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let timestamp: Date
    public let direction: BLETraceDirection
    public let characteristicUUID: String
    public let summary: String
    public let hexPayload: String
    public let durationMs: Double
    public let errorMessage: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        direction: BLETraceDirection,
        characteristicUUID: String,
        summary: String,
        hexPayload: String = "",
        durationMs: Double = 0,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.direction = direction
        self.characteristicUUID = characteristicUUID
        self.summary = summary
        self.hexPayload = hexPayload
        self.durationMs = durationMs
        self.errorMessage = errorMessage
    }
}

public struct CharacteristicDump: Sendable, Equatable, Identifiable {
    public var id: String { "\(serviceUUID)-\(characteristicUUID)" }
    public let serviceUUID: String
    public let characteristicUUID: String
    public let propertiesSummary: String
    public let byteCount: Int
    public let hexString: String
    public let asciiPreview: String
    public let error: String?

    public init(
        serviceUUID: String,
        characteristicUUID: String,
        propertiesSummary: String,
        byteCount: Int,
        hexString: String,
        asciiPreview: String,
        error: String? = nil
    ) {
        self.serviceUUID = serviceUUID
        self.characteristicUUID = characteristicUUID
        self.propertiesSummary = propertiesSummary
        self.byteCount = byteCount
        self.hexString = hexString
        self.asciiPreview = asciiPreview
        self.error = error
    }
}
