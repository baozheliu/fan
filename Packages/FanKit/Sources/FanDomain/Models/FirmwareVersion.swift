import Foundation

/// Semantic firmware version (e.g. "1.3", "1.10", "2.0").
public struct FirmwareVersion: Sendable, Equatable, Hashable, Comparable, Codable, CustomStringConvertible {
    public let major: Int
    public let minor: Int

    public init(major: Int, minor: Int) {
        self.major = max(0, major)
        self.minor = max(0, minor)
    }

    /// Parses decimal marker byte from `FEE2` `DATA_VERSION` (major * 10 + minor, e.g. 20 -> 2.0).
    public init?(markerByte: UInt8) {
        guard markerByte > 0 else { return nil }
        self.major = Int(markerByte / 10)
        self.minor = Int(markerByte % 10)
    }

    public init?(string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ".")
        guard parts.count == 2,
              let maj = Int(parts[0]),
              let min = Int(parts[1]),
              maj >= 0, min >= 0
        else { return nil }
        self.major = maj
        self.minor = min
    }

    public var description: String {
        "\(major).\(minor)"
    }

    public var displayTag: String {
        "V\(major).\(minor)"
    }

    public static func < (lhs: FirmwareVersion, rhs: FirmwareVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        return lhs.minor < rhs.minor
    }
}

/// Capabilities gated by WITRN firmware version milestones.
public enum FirmwareFeature: String, Sendable, Hashable, CaseIterable {
    case autoBootOnSpeed
    case autoBootOnTurbo
    case turbo
    case turboTime
    case turbo2Byte
    case turboCountdown
    case turboReadable
    case lightControl
    case nightMode
    case undervoltageProtection
    case bleName
    case bleSn
    case ecoMode
    case softwareCoulombCounter
}

public enum FirmwareFeatureGate {
    public static func enabledFeatures(for version: FirmwareVersion?) -> Set<FirmwareFeature> {
        var set: Set<FirmwareFeature> = [.autoBootOnSpeed, .autoBootOnTurbo]
        guard let version else { return set }

        if version >= FirmwareVersion(major: 1, minor: 3) {
            set.formUnion([.turbo, .turboTime, .lightControl, .bleName])
        }
        if version >= FirmwareVersion(major: 1, minor: 5) {
            set.formUnion([.turbo2Byte, .turboCountdown, .turboReadable])
            set.remove(.bleName)
        }
        if version >= FirmwareVersion(major: 1, minor: 6) {
            set.formUnion([.nightMode, .undervoltageProtection])
        }
        if version >= FirmwareVersion(major: 1, minor: 7) {
            set.insert(.bleSn)
        }
        if version >= FirmwareVersion(major: 1, minor: 9) {
            set.insert(.ecoMode)
        }
        if version >= FirmwareVersion(major: 2, minor: 0) {
            set.insert(.softwareCoulombCounter)
        }
        return set
    }
}

/// Runtime capabilities resolved from BOTH discovered GATT characteristics and firmware version.
public struct DeviceCapabilities: Sendable, Equatable, Codable {
    public var supportsGear: Bool
    public var supportsSpeed: Bool
    public var supportsTimer: Bool
    public var supportsNaturalWind: Bool
    public var supportsShutdownDelay: Bool
    public var supportsGearDownMode: Bool
    public var supportsSpeedCalibration: Bool
    public var supportsEcoMode: Bool
    public var supportsReadCurve: Bool
    public var supportsWriteCurve: Bool
    public var supportsSaveCurve: Bool
    public var supportsTurbo: Bool
    public var supportsReadTurbo: Bool
    public var turboTimeMaxSeconds: Int
    public var supportsLight: Bool
    public var supportsNightMode: Bool
    public var supportsBleSn: Bool
    public var supportsBattery: Bool
    public var supportsPowerStatus: Bool
    public var supportsMotorInfo: Bool
    public var supportsPowerConfig: Bool
    public var supportsUndervoltageDisplay: Bool

    public init(
        supportsGear: Bool = false,
        supportsSpeed: Bool = false,
        supportsTimer: Bool = false,
        supportsNaturalWind: Bool = false,
        supportsShutdownDelay: Bool = false,
        supportsGearDownMode: Bool = false,
        supportsSpeedCalibration: Bool = false,
        supportsEcoMode: Bool = false,
        supportsReadCurve: Bool = false,
        supportsWriteCurve: Bool = false,
        supportsSaveCurve: Bool = false,
        supportsTurbo: Bool = false,
        supportsReadTurbo: Bool = false,
        turboTimeMaxSeconds: Int = 0,
        supportsLight: Bool = false,
        supportsNightMode: Bool = false,
        supportsBleSn: Bool = false,
        supportsBattery: Bool = false,
        supportsPowerStatus: Bool = false,
        supportsMotorInfo: Bool = false,
        supportsPowerConfig: Bool = false,
        supportsUndervoltageDisplay: Bool = false
    ) {
        self.supportsGear = supportsGear
        self.supportsSpeed = supportsSpeed
        self.supportsTimer = supportsTimer
        self.supportsNaturalWind = supportsNaturalWind
        self.supportsShutdownDelay = supportsShutdownDelay
        self.supportsGearDownMode = supportsGearDownMode
        self.supportsSpeedCalibration = supportsSpeedCalibration
        self.supportsEcoMode = supportsEcoMode
        self.supportsReadCurve = supportsReadCurve
        self.supportsWriteCurve = supportsWriteCurve
        self.supportsSaveCurve = supportsSaveCurve
        self.supportsTurbo = supportsTurbo
        self.supportsReadTurbo = supportsReadTurbo
        self.turboTimeMaxSeconds = turboTimeMaxSeconds
        self.supportsLight = supportsLight
        self.supportsNightMode = supportsNightMode
        self.supportsBleSn = supportsBleSn
        self.supportsBattery = supportsBattery
        self.supportsPowerStatus = supportsPowerStatus
        self.supportsMotorInfo = supportsMotorInfo
        self.supportsPowerConfig = supportsPowerConfig
        self.supportsUndervoltageDisplay = supportsUndervoltageDisplay
    }
}
