import Foundation

public enum ChargeState: Sendable, Equatable, Hashable, Codable {
    case idle
    case charging
    case discharging
    case unknown(UInt8)

    public init(rawByte: UInt8) {
        switch rawByte {
        case 0: self = .idle
        case 1: self = .charging
        case 2: self = .discharging
        default: self = .unknown(rawByte)
        }
    }

    public var displayName: String {
        switch self {
        case .idle: "待机中"
        case .charging: "充电中"
        case .discharging: "放电中"
        case .unknown(let code): "未知(\(code))"
        }
    }
}

public struct BatteryTelemetry: Sendable, Equatable, Codable {
    public let voltageMv: Int
    /// Signed raw current from `FFD1`. Direction is confirmed using `PowerPortStatus.chargeState`.
    public let rawCurrentMa: Int
    public let capacityMwh: Int?
    public let chargedMwh: Int?
    public let dischargedMwh: Int?
    public let remainingMwh: Int?
    public let temperatureC: Int?
    public let chargeTimeSeconds: Int?
    public let dischargeTimeSeconds: Int?
    /// V2.0 38-byte `FFD1` trailing fields (offsets 30..37).
    public let undervoltageMv: Int?
    public let noLoadVoltageMv: Int?
    public let coulombDeltaMwh: Int?
    public let rawByteCount: Int

    public init(
        voltageMv: Int,
        rawCurrentMa: Int,
        capacityMwh: Int? = nil,
        chargedMwh: Int? = nil,
        dischargedMwh: Int? = nil,
        remainingMwh: Int? = nil,
        temperatureC: Int? = nil,
        chargeTimeSeconds: Int? = nil,
        dischargeTimeSeconds: Int? = nil,
        undervoltageMv: Int? = nil,
        noLoadVoltageMv: Int? = nil,
        coulombDeltaMwh: Int? = nil,
        rawByteCount: Int = 30
    ) {
        self.voltageMv = voltageMv
        self.rawCurrentMa = rawCurrentMa
        self.capacityMwh = capacityMwh
        self.chargedMwh = chargedMwh
        self.dischargedMwh = dischargedMwh
        self.remainingMwh = remainingMwh
        self.temperatureC = temperatureC
        self.chargeTimeSeconds = chargeTimeSeconds
        self.dischargeTimeSeconds = dischargeTimeSeconds
        self.undervoltageMv = undervoltageMv
        self.noLoadVoltageMv = noLoadVoltageMv
        self.coulombDeltaMwh = coulombDeltaMwh
        self.rawByteCount = rawByteCount
    }

    public var voltageV: Double { Double(voltageMv) / 1000.0 }
    public var absoluteCurrentMa: Int { abs(rawCurrentMa) }
    public var powerW: Double { Double(voltageMv) * Double(abs(rawCurrentMa)) / 1_000_000.0 }

    /// Device-reported battery percentage when `remainingMwh` is valid within `0...capacityMwh`.
    public var reportedPercent: Double? {
        guard let cap = capacityMwh, cap > 0,
              let rem = remainingMwh, rem >= 0, rem <= cap
        else { return nil }
        return (Double(rem) / Double(cap)) * 100.0
    }
}

public struct PowerPortStatus: Sendable, Equatable, Codable {
    public let vbusMv: Int
    public let vbusMa: Int?
    public let vbusConnected: Bool
    public let powC: UInt8
    public let chargeState: ChargeState
    public let usbCOutputEnabled: Bool?
    public let usbCInputEnabled: Bool?
    public let highVoltageInput: Bool?

    public init(
        vbusMv: Int,
        vbusMa: Int?,
        vbusConnected: Bool,
        powC: UInt8,
        chargeState: ChargeState,
        usbCOutputEnabled: Bool? = nil,
        usbCInputEnabled: Bool? = nil,
        highVoltageInput: Bool? = nil
    ) {
        self.vbusMv = vbusMv
        self.vbusMa = vbusMa
        self.vbusConnected = vbusConnected
        self.powC = powC
        self.chargeState = chargeState
        self.usbCOutputEnabled = usbCOutputEnabled
        self.usbCInputEnabled = usbCInputEnabled
        self.highVoltageInput = highVoltageInput
    }

    public var vbusV: Double { Double(vbusMv) / 1000.0 }

    /// True when an external USB-C source or sink is actually present.
    /// Guards against firmware variants that send `0 mV / 0 mA` instead of `0x7FFF` when unplugged.
    public var isEffectivelyConnected: Bool {
        if chargeState == .charging { return true }
        if vbusMv >= 1500 { return true }
        if vbusConnected, let ma = vbusMa, abs(ma) > 0 { return true }
        return false
    }

    /// Directly measured USB-C port power (Watts) when both VBUS voltage and non-zero current are reported.
    public var measuredPowerW: Double? {
        guard isEffectivelyConnected, vbusMv >= 1000, let ma = vbusMa, abs(ma) > 0 else { return nil }
        return vbusV * Double(abs(ma)) / 1000.0
    }
}

public struct MotorTelemetry: Sendable, Equatable, Codable {
    public let currentMa: Int
    public let isBlocked: Bool?
    public let voltageMv: Int?
    public let isCompatMode: Bool

    public init(
        currentMa: Int,
        isBlocked: Bool? = nil,
        voltageMv: Int? = nil,
        isCompatMode: Bool = false
    ) {
        self.currentMa = currentMa
        self.isBlocked = isBlocked
        self.voltageMv = voltageMv
        self.isCompatMode = isCompatMode
    }

    public var voltageV: Double? {
        voltageMv.map { Double($0) / 1000.0 }
    }

    public func powerW(fallbackBatteryMv: Int?) -> Double? {
        guard let v = voltageMv ?? fallbackBatteryMv else { return nil }
        return Double(currentMa) * Double(v) / 1_000_000.0
    }
}

/// Read-only snapshot of `FFD4` power IC configuration registers.
/// Writing to power IC registers is intentionally disabled at compile time for hardware safety.
public struct PowerConfigSnapshot: Sendable, Equatable, Codable {
    public let powLevel: UInt8
    public let powVersion: UInt8
    public let sinkProtocolCode: UInt8
    public let sourceProtocolCode: UInt8
    public let coreTempC: Int
    public let reg1A: UInt8
    public let reg1C: UInt8
    public let reg1D: UInt8
    public let reg1E: UInt8
    public let reg2A: UInt8
    public let reg2B: UInt8
    public let reg2C: UInt8

    public init(
        powLevel: UInt8,
        powVersion: UInt8,
        sinkProtocolCode: UInt8,
        sourceProtocolCode: UInt8,
        coreTempC: Int,
        reg1A: UInt8,
        reg1C: UInt8,
        reg1D: UInt8,
        reg1E: UInt8,
        reg2A: UInt8,
        reg2B: UInt8,
        reg2C: UInt8
    ) {
        self.powLevel = powLevel
        self.powVersion = powVersion
        self.sinkProtocolCode = sinkProtocolCode
        self.sourceProtocolCode = sourceProtocolCode
        self.coreTempC = coreTempC
        self.reg1A = reg1A
        self.reg1C = reg1C
        self.reg1D = reg1D
        self.reg1E = reg1E
        self.reg2A = reg2A
        self.reg2B = reg2B
        self.reg2C = reg2C
    }
}

public enum DashboardMetricCategory: String, Sendable, CaseIterable, Identifiable {
    case control = "控制"
    case battery = "电池"
    case powerPort = "充放电"
    case motor = "电机"

    public var id: String { rawValue }
}

public enum DashboardMetricKind: String, Sendable, CaseIterable, Codable, Identifiable {
    case pwm
    case timerRemaining
    case batteryPercent
    case batteryVoltage
    case batteryCurrent
    case batteryPower
    case chargeState
    case vbusVoltage
    case motorCurrent
    case motorVoltage

    public var id: String { rawValue }

    public var category: DashboardMetricCategory {
        switch self {
        case .pwm, .timerRemaining: .control
        case .batteryPercent, .batteryVoltage, .batteryCurrent, .batteryPower: .battery
        case .chargeState, .vbusVoltage: .powerPort
        case .motorCurrent, .motorVoltage: .motor
        }
    }

    public var title: String {
        switch self {
        case .pwm: "当前风速"
        case .timerRemaining: "定时关机"
        case .batteryPercent: "剩余电量"
        case .batteryVoltage: "电池电压"
        case .batteryCurrent: "电池电流"
        case .batteryPower: "实时功耗"
        case .chargeState: "电源状态"
        case .vbusVoltage: "接口电压"
        case .motorCurrent: "电机电流"
        case .motorVoltage: "电机电压"
        }
    }

    public static let defaultSelection: [DashboardMetricKind] = [
        .batteryPercent,
        .batteryVoltage,
        .batteryCurrent,
        .batteryPower,
    ]
}

/// Customizable interactive control cards displayed on the Home (`风力`) screen.
public enum ControlTileKind: String, Sendable, CaseIterable, Codable, Identifiable {
    case naturalWind
    case turbo
    case timer
    case light
    case ecoMode
    case alwaysOnBluetooth
    case gearDownMode
    case batteryOverview
    case livePower

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .naturalWind: "自然风"
        case .turbo: "极速风"
        case .timer: "定时关机"
        case .light: "夜间熄灯"
        case .ecoMode: "节能续航"
        case .alwaysOnBluetooth: "蓝牙常连"
        case .gearDownMode: "机身「-」键"
        case .batteryOverview: "电池续航"
        case .livePower: "实时功耗"
        }
    }

    public var subtitle: String {
        switch self {
        case .naturalWind: "开关自然起伏风"
        case .turbo: "一键满载送风与时长"
        case .timer: "设定倒计时自动停转"
        case .light: "开关机身指示灯"
        case .ecoMode: "低电柔和降速省电"
        case .alwaysOnBluetooth: "切换停转不断蓝牙"
        case .gearDownMode: "切换逐级减挡或直接关机"
        case .batteryOverview: "查看电量百分比与续航"
        case .livePower: "查看实时瓦数与电流"
        }
    }

    public var iconName: String {
        switch self {
        case .naturalWind: "wind"
        case .turbo: "bolt.fill"
        case .timer: "timer"
        case .light: "moon.fill"
        case .ecoMode: "leaf"
        case .alwaysOnBluetooth: "dot.radiowaves.left.and.right"
        case .gearDownMode: "power"
        case .batteryOverview: "battery.75percent"
        case .livePower: "gauge.with.dots.needle.33percent"
        }
    }

    public static let defaultOrder: [ControlTileKind] = [
        .naturalWind,
        .turbo,
        .timer,
        .light,
    ]
}
