import Foundation

public enum FanValidation {
    public static let maxTimerSeconds = 65_535
    public static let maxShutdownDelaySeconds = 65_535
    public static let minNonZeroShutdownDelaySeconds = 10
    public static let standardCurveLength = 128

    public static func validateGear(_ gear: Int) throws -> Int {
        guard (0...4).contains(gear) else {
            throw FanBLEError.invalidParameter("档位必须在 0 到 4 之间")
        }
        return gear
    }

    public static func validateSpeed(_ percent: Int) throws -> Int {
        guard (0...100).contains(percent) else {
            throw FanBLEError.invalidParameter("风速必须在 0% 到 100% 之间")
        }
        return percent
    }

    public static func validateTimerSeconds(_ seconds: Int) throws -> Int {
        guard (0...maxTimerSeconds).contains(seconds) else {
            throw FanBLEError.invalidParameter("定时时长必须在 0 到 \(maxTimerSeconds) 秒之间")
        }
        return seconds
    }

    public static func validateTurboSeconds(_ seconds: Int, maxSeconds: Int) throws -> Int {
        let upper = max(199, maxSeconds)
        guard (0...upper).contains(seconds) else {
            throw FanBLEError.invalidParameter("Turbo 时长必须在 0 到 \(upper) 秒之间")
        }
        return seconds
    }

    /// 0 means never sleep; non-zero values are clamped to minimum 10 seconds per device firmware spec.
    public static func normalizeShutdownDelay(_ seconds: Int) throws -> Int {
        guard (0...maxShutdownDelaySeconds).contains(seconds) else {
            throw FanBLEError.invalidParameter("蓝牙休眠延时必须在 0 到 \(maxShutdownDelaySeconds) 秒之间")
        }
        return seconds == 0 ? 0 : max(minNonZeroShutdownDelaySeconds, seconds)
    }

    public static func validateSpeedCalibration(_ speeds: [Int]) throws -> [Int] {
        guard speeds.count == 4 else {
            throw FanBLEError.invalidParameter("档位风速校准必须包含 4 个档位值")
        }
        for s in speeds {
            _ = try validateSpeed(s)
        }
        for i in 1..<speeds.count where speeds[i] < speeds[i - 1] {
            throw FanBLEError.invalidParameter("1~4 档风速必须按从低到高非递减排列")
        }
        return speeds
    }

    public static func validateCurvePoints(_ points: [Int]) throws -> [Int] {
        guard points.count == standardCurveLength else {
            throw FanBLEError.invalidParameter("自然风曲线必须恰好包含 \(standardCurveLength) 个数据点")
        }
        return try points.map { try validateSpeed($0) }
    }

    public static func calculateCapacityMwh(mah: Int, nominalVoltageV: Double) throws -> Int {
        guard (1...100_000).contains(mah) else {
            throw FanBLEError.invalidParameter("电池容量 mAh 必须在 1 到 100000 之间")
        }
        guard nominalVoltageV.isFinite, nominalVoltageV > 0, nominalVoltageV <= 30 else {
            throw FanBLEError.invalidParameter("电池电压必须在 0 到 30V 之间")
        }
        let mwh = Int((Double(mah) * nominalVoltageV).rounded())
        guard (1...3_000_000).contains(mwh) else {
            throw FanBLEError.invalidParameter("换算后的能量 mWh 超出有效范围")
        }
        return mwh
    }
}

/// Voltage-to-SOC reference table (21700 / VTC6-style lithium-ion discharge curve: 3000mV..4175mV).
public enum BatteryEstimator {
    private static let table: [(mv: Double, pct: Double)] = [
        (3000, 0),
        (3250, 5),
        (3400, 10),
        (3500, 18),
        (3600, 28),
        (3680, 40),
        (3740, 52),
        (3810, 64),
        (3900, 76),
        (4000, 88),
        (4100, 96),
        (4175, 100),
    ]

    public static func estimatePercent(voltageMv: Int) -> Double {
        let v = Double(voltageMv)
        if v <= table[0].mv { return 0 }
        if v >= table[table.count - 1].mv { return 100 }

        for i in 0..<(table.count - 1) {
            let p0 = table[i]
            let p1 = table[i + 1]
            if v >= p0.mv && v <= p1.mv {
                let ratio = (v - p0.mv) / (p1.mv - p0.mv)
                return p0.pct + ratio * (p1.pct - p0.pct)
            }
        }
        return 0
    }

    /// Estimated remaining runtime in minutes while discharging (>= 10mA).
    public static func estimatedRuntimeMinutes(
        remainingMwh: Int?,
        voltageMv: Int,
        dischargeCurrentMa: Int
    ) -> Int? {
        guard let rem = remainingMwh, rem > 0,
              voltageMv > 2000,
              dischargeCurrentMa >= 10
        else { return nil }
        let powerMw = Double(voltageMv) * Double(dischargeCurrentMa) / 1000.0
        guard powerMw > 1.0 else { return nil }
        return Int((Double(rem) / powerMw * 60.0).rounded())
    }
}
