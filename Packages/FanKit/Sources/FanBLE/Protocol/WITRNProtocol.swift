import FanDomain
import Foundation

/// Binary and ASCII encoders/decoders for WITRN W96D / W96P / W66D BLE GATT characteristics.
public enum WITRNProtocol {
    // MARK: - Primitive Big-Endian Helpers

    public static func readUInt16BE(_ data: Data, at offset: Int) throws -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else {
            throw FanBLEError.protocolError("数据长度不足，无法读取 uint16BE @\(offset) (len=\(data.count))")
        }
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return (b0 << 8) | b1
    }

    public static func readInt16BE(_ data: Data, at offset: Int) throws -> Int16 {
        Int16(bitPattern: try readUInt16BE(data, at: offset))
    }

    public static func readUInt32BE(_ data: Data, at offset: Int) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else {
            throw FanBLEError.protocolError("数据长度不足，无法读取 uint32BE @\(offset) (len=\(data.count))")
        }
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
    }

    public static func packUInt16BE(_ value: Int) -> Data {
        let clamped = UInt16(clamping: max(0, min(65_535, value)))
        return Data([UInt8(clamped >> 8), UInt8(clamped & 0xFF)])
    }

    public static func packUInt32BE(_ value: UInt32) -> Data {
        Data([
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF),
        ])
    }

    // MARK: - Command Builders

    public static func encodeBatteryCapacityCommand(mwh: Int) throws -> Data {
        guard (1...3_000_000).contains(mwh) else {
            throw FanBLEError.invalidParameter("电池容量 mWh 超出有效范围 (1...3000000)")
        }
        return Data("BAT_CAP=\(mwh),".utf8)
    }

    public static func encodeClearBatteryStatsCommand() -> Data {
        Data("BAT_CLR=0,".utf8)
    }

    public static func encodeBleSnCommand(enabled: Bool) -> Data {
        Data("BLE_SN=\(enabled ? 1 : 0),".utf8)
    }

    public static func encodeNatureWindSaveCommand() -> Data {
        Data([0x01])
    }

    public static func encodeNatureWindRestoreDefaultCommand() -> Data {
        Data([0x02])
    }

    /// Encodes `FFF8` Turbo duration: 1 byte for V1.3–1.4 (max 199s), 2 bytes BE for V1.5+ (max 600s).
    public static func encodeTurboDuration(_ seconds: Int, byteWidth: Int) throws -> Data {
        let maxSeconds = byteWidth >= 2 ? 600 : 199
        let valid = try FanValidation.validateTurboSeconds(seconds, maxSeconds: maxSeconds)
        if byteWidth >= 2 {
            return packUInt16BE(valid)
        }
        return Data([UInt8(valid)])
    }

    /// Read-Modify-Write encoder for `FFF7` (4 bytes on V1.0–1.8, 5 bytes on V1.9+ with Eco Mode byte).
    public static func encodeSpeedCalibration(
        speeds: [Int],
        ecoMode: Bool?,
        existingRawLength: Int,
        existingFifthByte: UInt8?
    ) throws -> Data {
        let validated = try FanValidation.validateSpeedCalibration(speeds)
        var bytes = validated.map { UInt8($0) }
        if existingRawLength >= 5 || ecoMode != nil {
            let fifth: UInt8
            if let ecoMode {
                fifth = ecoMode ? 1 : 0
            } else {
                fifth = existingFifthByte ?? 0
            }
            bytes.append(fifth)
        }
        return Data(bytes)
    }

    // MARK: - Parsers

    public static func parseSpeedCalibration(_ data: Data) throws -> (speeds: [Int], ecoMode: Bool?, rawLength: Int) {
        guard data.count >= 4 else {
            throw FanBLEError.protocolError("FFF7 档位校准长度不足：\(data.count) 字节")
        }
        let speeds = (0..<4).map { Int(data[data.startIndex + $0]) }
        let eco: Bool? = data.count >= 5 ? (data[data.startIndex + 4] != 0) : nil
        return (speeds, eco, data.count)
    }

    public static func parseTurboDuration(_ data: Data) throws -> (seconds: Int, byteWidth: Int) {
        switch data.count {
        case 1:
            let val = Int(data[data.startIndex])
            guard val <= 199 else {
                throw FanBLEError.protocolError("1 字节 Turbo 时长超出上限：\(val)")
            }
            return (val, 1)
        case 2:
            let val = Int(try readUInt16BE(data, at: 0))
            guard val <= 600 else {
                throw FanBLEError.protocolError("2 字节 Turbo 时长超出上限：\(val)")
            }
            return (val, 2)
        default:
            throw FanBLEError.protocolError("FFF8 Turbo 时长字节长度异常：\(data.count)")
        }
    }

    public static func parseBleSn(_ data: Data) throws -> Bool? {
        let raw = String(decoding: data, as: UTF8.self)
        let prefix = raw.split(separator: "\0", maxSplits: 1).first.map(String.init) ?? raw
        if prefix.uppercased().hasPrefix("READY") {
            return nil
        }
        if let range = prefix.range(of: #"BLE_SN=?([01])"#, options: .regularExpression) {
            let matched = prefix[range]
            if matched.hasSuffix("1") { return true }
            if matched.hasSuffix("0") { return false }
        }
        throw FanBLEError.protocolError("无法解析 FFC1 序列号广播状态：\(prefix)")
    }

    public static func parseBatteryInfo(_ data: Data) throws -> BatteryTelemetry {
        guard data.count >= 4 else {
            throw FanBLEError.protocolError("FFD1 电池数据不足：\(data.count) 字节")
        }
        let voltageMv = Int(try readUInt16BE(data, at: 0))
        let currentMa = Int(try readInt16BE(data, at: 2))
        let capacityMwh = data.count >= 8 ? Int(try readUInt32BE(data, at: 4)) : nil
        let chargedMwh = data.count >= 12 ? Int(try readUInt32BE(data, at: 8)) : nil
        let dischargedMwh = data.count >= 16 ? Int(try readUInt32BE(data, at: 12)) : nil
        let remainingMwh = data.count >= 20 ? Int(try readUInt32BE(data, at: 16)) : nil
        let rawTemp = data.count >= 22 ? Int(try readInt16BE(data, at: 20)) : nil
        let tempC = (rawTemp == 0x7FFF || rawTemp == nil) ? nil : rawTemp
        let chgTimeS = data.count >= 26 ? Int(try readUInt32BE(data, at: 22)) : nil
        let dchgTimeS = data.count >= 30 ? Int(try readUInt32BE(data, at: 26)) : nil

        // W96D V2.0 38-byte extension: [30..31] UVLO mV, [32..33] no-load base voltage mV, [34..37] delta mWh (int32 BE)
        let undervoltageMv = data.count >= 32 ? Int(try readUInt16BE(data, at: 30)) : nil
        let noLoadVoltageMv = data.count >= 34 ? Int(try readUInt16BE(data, at: 32)) : nil
        let coulombDeltaMwh: Int? = data.count >= 38
            ? Int(Int32(bitPattern: try readUInt32BE(data, at: 34)))
            : nil

        return BatteryTelemetry(
            voltageMv: voltageMv,
            rawCurrentMa: currentMa,
            capacityMwh: capacityMwh,
            chargedMwh: chargedMwh,
            dischargedMwh: dischargedMwh,
            remainingMwh: remainingMwh,
            temperatureC: tempC,
            chargeTimeSeconds: chgTimeS,
            dischargeTimeSeconds: dchgTimeS,
            undervoltageMv: undervoltageMv,
            noLoadVoltageMv: noLoadVoltageMv,
            coulombDeltaMwh: coulombDeltaMwh,
            rawByteCount: data.count
        )
    }

    public static func parsePowerStatus(_ data: Data) throws -> PowerPortStatus {
        guard data.count >= 8 else {
            throw FanBLEError.protocolError("FFD2 电源状态不足：\(data.count) 字节")
        }
        let vbusMv = Int(try readUInt32BE(data, at: 0))
        let rawCurrentU16 = try readUInt16BE(data, at: 4)
        let vbusConnected = rawCurrentU16 != 0x7FFF
        let vbusMa: Int? = vbusConnected ? Int(Int16(bitPattern: rawCurrentU16)) : nil
        let powC = data[data.startIndex + 6]
        let powSta = data[data.startIndex + 7]

        func parseSwitchFlag(offset: Int) -> Bool? {
            guard data.count > offset else { return nil }
            let byte = data[data.startIndex + offset]
            guard byte <= 1 else { return nil }
            return byte == 0 // 0 = enabled, 1 = disabled
        }

        return PowerPortStatus(
            vbusMv: vbusMv,
            vbusMa: vbusMa,
            vbusConnected: vbusConnected,
            powC: powC,
            chargeState: ChargeState(rawByte: powSta),
            usbCOutputEnabled: parseSwitchFlag(offset: 8),
            usbCInputEnabled: parseSwitchFlag(offset: 9),
            highVoltageInput: parseSwitchFlag(offset: 10)
        )
    }

    public static func parseMotorInfo(_ data: Data) throws -> MotorTelemetry {
        guard data.count >= 2 else {
            throw FanBLEError.protocolError("FFD3 电机数据不足：\(data.count) 字节")
        }
        let currentMa = Int(try readUInt16BE(data, at: 0))
        if data.count == 2 {
            return MotorTelemetry(currentMa: currentMa, isBlocked: nil, voltageMv: nil, isCompatMode: true)
        }
        guard data.count >= 5 else {
            throw FanBLEError.protocolError("FFD3 电机数据长度异常：\(data.count) 字节")
        }
        let statusByte = data[data.startIndex + 2]
        let blocked = (statusByte & 0xF7) == 1
        let rawVoltage = Int(try readUInt16BE(data, at: data.count - 2))
        let voltageMv: Int? = rawVoltage > 20_000 ? nil : rawVoltage
        return MotorTelemetry(
            currentMa: currentMa,
            isBlocked: blocked,
            voltageMv: voltageMv,
            isCompatMode: false
        )
    }

    public static func parsePowerConfig(_ data: Data) throws -> PowerConfigSnapshot {
        guard data.count >= 16 else {
            throw FanBLEError.protocolError("FFD4 电源配置长度不足：\(data.count) 字节")
        }
        let base = data.startIndex
        return PowerConfigSnapshot(
            powLevel: data[base + 0],
            powVersion: data[base + 1],
            sinkProtocolCode: data[base + 2],
            sourceProtocolCode: data[base + 3],
            coreTempC: Int(try readInt16BE(data, at: 4)),
            reg1A: data[base + 6],
            reg1C: data[base + 7],
            reg1D: data[base + 8],
            reg1E: data[base + 9],
            reg2A: data[base + 13],
            reg2B: data[base + 14],
            reg2C: data[base + 15]
        )
    }

    public static func parseNaturalWindCurve(_ data: Data) throws -> NaturalWindCurve {
        guard data.count == FanValidation.standardCurveLength else {
            throw FanBLEError.protocolError("FFE3 自然风曲线长度应为 128 字节，实际为 \(data.count)")
        }
        let points = data.map { min(100, Int($0)) }
        return NaturalWindCurve(points: points, totalSeconds: 256)
    }

    public static func encodeNaturalWindCurve(_ curve: NaturalWindCurve) throws -> Data {
        let valid = try FanValidation.validateCurvePoints(curve.points)
        return Data(valid.map { UInt8($0) })
    }
}

public enum CapabilityResolver {
    public static func resolve(
        descriptors: [String: GATTCharacteristicDescriptor],
        firmwareVersion: FirmwareVersion?,
        turboDurationByteWidth: Int?,
        speedCalibByteWidth: Int?
    ) -> DeviceCapabilities {
        func canRead(_ uuid: String) -> Bool {
            descriptors[uuid.uppercased()]?.properties.contains(.read) == true
        }
        func canWrite(_ uuid: String) -> Bool {
            guard let props = descriptors[uuid.uppercased()]?.properties else { return false }
            return props.contains(.write) || props.contains(.writeWithoutResponse)
        }
        func canBoth(_ uuid: String) -> Bool { canRead(uuid) && canWrite(uuid) }

        let features = FirmwareFeatureGate.enabledFeatures(for: firmwareVersion)
        let turboMax: Int
        if canBoth(GATTUUIDs.Characteristic.turboTime) {
            if let width = turboDurationByteWidth {
                turboMax = width >= 2 ? 600 : 199
            } else if features.contains(.turbo2Byte) {
                turboMax = 600
            } else if features.contains(.turboTime) {
                turboMax = 199
            } else {
                turboMax = 0
            }
        } else {
            turboMax = 0
        }

        let ecoSupported = canBoth(GATTUUIDs.Characteristic.speedCalibration)
            && ((speedCalibByteWidth ?? 0) >= 5 || features.contains(.ecoMode))

        let hasTurboChar = canWrite(GATTUUIDs.Characteristic.turboMode)
        let hasLightChar = canWrite(GATTUUIDs.Characteristic.lightControl)

        return DeviceCapabilities(
            supportsGear: canWrite(GATTUUIDs.Characteristic.powerGear),
            supportsSpeed: canBoth(GATTUUIDs.Characteristic.fanSpeed),
            supportsTimer: canBoth(GATTUUIDs.Characteristic.timer),
            supportsNaturalWind: canBoth(GATTUUIDs.Characteristic.natureWind),
            supportsShutdownDelay: canBoth(GATTUUIDs.Characteristic.shutdownDelay),
            supportsGearDownMode: canBoth(GATTUUIDs.Characteristic.gearDownMode),
            supportsSpeedCalibration: canBoth(GATTUUIDs.Characteristic.speedCalibration),
            supportsEcoMode: ecoSupported,
            supportsReadCurve: canRead(GATTUUIDs.Characteristic.natureWindCurve),
            supportsWriteCurve: canBoth(GATTUUIDs.Characteristic.natureWindCurve),
            supportsSaveCurve: canBoth(GATTUUIDs.Characteristic.natureWindCurve)
                && canWrite(GATTUUIDs.Characteristic.natureWindCtrl),
            supportsTurbo: hasTurboChar && (firmwareVersion == nil || features.contains(.turbo)),
            supportsReadTurbo: canRead(GATTUUIDs.Characteristic.turboMode)
                && (firmwareVersion == nil || features.contains(.turboReadable)),
            turboTimeMaxSeconds: turboMax,
            supportsLight: hasLightChar && (firmwareVersion == nil || features.contains(.lightControl)),
            supportsNightMode: hasLightChar && features.contains(.nightMode),
            supportsBleSn: canBoth(GATTUUIDs.Characteristic.bleNameSn)
                && (firmwareVersion == nil || features.contains(.bleSn)),
            supportsBattery: canRead(GATTUUIDs.Characteristic.batteryInfo),
            supportsPowerStatus: canRead(GATTUUIDs.Characteristic.powerStatus),
            supportsMotorInfo: canRead(GATTUUIDs.Characteristic.motorInfo),
            supportsPowerConfig: canRead(GATTUUIDs.Characteristic.powerConfig),
            supportsUndervoltageDisplay: features.contains(.undervoltageProtection)
        )
    }
}
