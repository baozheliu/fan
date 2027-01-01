import Foundation

/// WITRN W96D / W96P / W66D BLE GATT Service & Characteristic UUIDs.
public enum GATTUUIDs {
    public static func full128(_ shortHex: String) -> String {
        "0000\(shortHex.uppercased())-0000-1000-8000-00805F9B34FB"
    }

    public static func shortLabel(for uuid: String) -> String {
        let upper = uuid.uppercased()
        if upper.hasPrefix("0000"), upper.hasSuffix("-0000-1000-8000-00805F9B34FB"), upper.count == 36 {
            let start = upper.index(upper.startIndex, offsetBy: 4)
            let end = upper.index(start, offsetBy: 4)
            return String(upper[start..<end])
        }
        return upper
    }

    public enum Service {
        public static let main = full128("FFF0")
        public static let natureWind = full128("FFE0")
        public static let power = full128("FFD0")
        public static let bleConfig = full128("FFC0")
        public static let dfu = full128("FEE0")

        public static let all: [String] = [main, natureWind, power, bleConfig, dfu]
    }

    public enum Characteristic {
        // FFF0 - Main Fan Control
        public static let powerGear = full128("FFF1")
        public static let timer = full128("FFF2")
        public static let fanSpeed = full128("FFF3")
        public static let natureWind = full128("FFF4")
        public static let shutdownDelay = full128("FFF5")
        public static let gearDownMode = full128("FFF6")
        public static let speedCalibration = full128("FFF7")
        public static let turboTime = full128("FFF8")
        public static let lightControl = full128("FFFA")
        public static let turboRemaining = full128("FFFB")
        public static let turboMode = full128("FFFC")

        // FFE0 - Natural Wind Curve
        public static let natureWindCount = full128("FFE1")
        public static let natureWindTime = full128("FFE2")
        public static let natureWindCurve = full128("FFE3")
        public static let natureWindCtrl = full128("FFE4")

        // FFD0 - Battery, Power & Motor Telemetry
        public static let batteryInfo = full128("FFD1")
        public static let powerStatus = full128("FFD2")
        public static let motorInfo = full128("FFD3")
        public static let powerConfig = full128("FFD4")

        // FFC0 - BLE Advertising Config
        public static let bleNameSn = full128("FFC1")

        // FEE0 - Device Info & DFU Channel
        public static let dfuWrite = full128("FEE1")
        public static let dfuNotify = full128("FEE2")
    }
}

public extension Data {
    var hexString: String {
        map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    var asciiPreview: String {
        let printable = map { byte -> Character in
            if byte >= 32 && byte <= 126 {
                return Character(UnicodeScalar(byte))
            }
            return "."
        }
        return String(printable)
    }
}
