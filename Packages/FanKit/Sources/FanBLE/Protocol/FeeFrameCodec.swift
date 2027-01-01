import FanDomain
import Foundation

/// WITRN `FEE0` (`FEE1` write / `FEE2` notify) framing protocol & CRC-8 table (`poly=0x31`, `init=0x89`).
public enum WITRNCRC8 {
    public static let initialValue: UInt8 = 0x89 // 137

    public static let table: [UInt8] = [
        0, 59, 118, 77, 236, 215, 154, 161, 227, 216, 149, 174, 15, 52, 121, 66,
        253, 198, 139, 176, 17, 42, 103, 92, 30, 37, 104, 83, 242, 201, 132, 191,
        193, 250, 183, 140, 45, 22, 91, 96, 34, 25, 84, 111, 206, 245, 184, 131,
        60, 7, 74, 113, 208, 235, 166, 157, 223, 228, 169, 146, 51, 8, 69, 126,
        185, 130, 207, 244, 85, 110, 35, 24, 90, 97, 44, 23, 182, 141, 192, 251,
        68, 127, 50, 9, 168, 147, 222, 229, 167, 156, 209, 234, 75, 112, 61, 6,
        120, 67, 14, 53, 148, 175, 226, 217, 155, 160, 237, 214, 119, 76, 1, 58,
        133, 190, 243, 200, 105, 82, 31, 36, 200, 93, 16, 43, 138, 177, 252, 199,
        73, 114, 63, 4, 165, 158, 211, 232, 170, 145, 220, 231, 70, 125, 48, 11,
        180, 143, 194, 249, 88, 99, 46, 21, 87, 108, 33, 26, 187, 128, 205, 246,
        136, 179, 254, 197, 100, 95, 18, 41, 107, 80, 29, 38, 135, 188, 241, 202,
        117, 78, 3, 56, 153, 162, 239, 212, 150, 173, 224, 219, 122, 65, 12, 55,
        240, 203, 134, 189, 28, 39, 106, 81, 19, 40, 200, 94, 255, 196, 137, 178,
        13, 54, 123, 64, 225, 218, 151, 172, 238, 213, 152, 163, 2, 57, 116, 79,
        49, 10, 71, 124, 221, 230, 171, 144, 210, 233, 164, 159, 62, 5, 72, 115,
        204, 247, 186, 129, 32, 27, 86, 109, 47, 20, 89, 98, 195, 248, 181, 142,
    ]

    public static func update(_ crc: UInt8, byte: UInt8) -> UInt8 {
        table[Int(crc ^ byte)]
    }

    public static func calculate(_ data: Data) -> UInt8 {
        var crc = initialValue
        for b in data {
            crc = table[Int(crc ^ b)]
        }
        return crc
    }
}

public enum FeeCommand {
    public static let ctrlNG: UInt8 = 0x01
    public static let ctrlOK: UInt8 = 0x02
    public static let ctrlGetVersion: UInt8 = 0x0A
    public static let ctrlGetSerialNumber: UInt8 = 0x0F

    public static let dataTypeVersion: UInt8 = 0x04
    public static let dataTypeSerialNumber: UInt8 = 0x0A

    public static func controlPayload(_ command: UInt8, needAck: Bool = true) -> Data {
        Data([needAck ? (command | 0x80) : command])
    }

    public static func parseVersion(from payload: Data) -> FirmwareVersion? {
        guard payload.count >= 2,
              (payload[payload.startIndex] & 0x7F) == dataTypeVersion
        else { return nil }
        return FirmwareVersion(markerByte: payload[payload.startIndex + 1])
    }

    public static func parseSerialNumber(from payload: Data) -> UInt32? {
        guard payload.count >= 5,
              (payload[payload.startIndex] & 0x7F) == dataTypeSerialNumber
        else { return nil }
        let base = payload.startIndex
        let b0 = UInt32(payload[base + 1])
        let b1 = UInt32(payload[base + 2])
        let b2 = UInt32(payload[base + 3])
        let b3 = UInt32(payload[base + 4])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }

    public static func buildVersionResponse(version: FirmwareVersion) -> Data {
        let marker = UInt8(clamping: version.major * 10 + version.minor)
        return Data([dataTypeVersion, marker])
    }

    public static func buildSerialNumberResponse(sn: UInt32) -> Data {
        Data([
            dataTypeSerialNumber,
            UInt8(sn & 0xFF),
            UInt8((sn >> 8) & 0xFF),
            UInt8((sn >> 16) & 0xFF),
            UInt8((sn >> 24) & 0xFF),
        ])
    }
}

/// Stateful framer/deframer for WITRN `FEE0` packets with 500ms partial-frame timeout protection.
public struct FeeFrameCodec: Sendable {
    private static let headByte: UInt8 = 0x55
    private static let maxPayloadLength = 300
    private static let rxTimeoutSeconds: TimeInterval = 0.5

    private enum Stage: Sendable {
        case waitHead
        case readKey
        case readLenLow
        case readLenHigh
        case readPayloadAndCrc
    }

    private var stage: Stage = .waitHead
    private var key: UInt8 = 0
    private var expectedLength: Int = 0
    private var runningCrc: UInt8 = WITRNCRC8.initialValue
    private var buffer: [UInt8] = []
    private var lastByteAt: Date?

    public init() {}

    /// Packs payload into `[0x55, key, lenLo^mask, lenHi^mask, payload^mask..., crc^mask]`.
    public static func pack(payload: Data, key: UInt8 = 0) throws -> Data {
        guard (1...maxPayloadLength).contains(payload.count) else {
            throw FanBLEError.invalidParameter("FEE0 帧载荷长度越界：\(payload.count)")
        }
        var frame = Data(capacity: payload.count + 5)
        frame.append(headByte)
        frame.append(key)
        frame.append(UInt8(payload.count & 0xFF))
        frame.append(UInt8((payload.count >> 8) & 0xFF))
        frame.append(payload)

        let crc = WITRNCRC8.calculate(frame)
        frame.append(crc)

        let mask = WITRNCRC8.table[Int(key)]
        if mask != 0 {
            for idx in 2..<frame.count {
                frame[idx] ^= mask
            }
        }
        return frame
    }

    public mutating func reset() {
        stage = .waitHead
        key = 0
        expectedLength = 0
        runningCrc = WITRNCRC8.initialValue
        buffer.removeAll(keepingCapacity: true)
        lastByteAt = nil
    }

    /// Consumes a chunk of received GATT notification bytes and returns all complete, CRC-verified payloads.
    public mutating func receive(_ data: Data, now: Date = Date()) -> [Data] {
        guard !data.isEmpty else { return [] }
        if stage != .waitHead, let last = lastByteAt, now.timeIntervalSince(last) > Self.rxTimeoutSeconds {
            reset()
        }

        var completed: [Data] = []
        for raw in data {
            consume(raw, now: now, into: &completed)
        }
        if stage != .waitHead {
            lastByteAt = now
        }
        return completed
    }

    private mutating func consume(_ raw: UInt8, now: Date, into completed: inout [Data]) {
        switch stage {
        case .waitHead:
            if raw == Self.headByte {
                stage = .readKey
                key = 0
                expectedLength = 0
                buffer.removeAll(keepingCapacity: true)
                runningCrc = WITRNCRC8.update(WITRNCRC8.initialValue, byte: Self.headByte)
                lastByteAt = now
            }

        case .readKey:
            key = raw
            runningCrc = WITRNCRC8.update(runningCrc, byte: raw)
            stage = .readLenLow

        case .readLenLow:
            let decoded = raw ^ WITRNCRC8.table[Int(key)]
            expectedLength = Int(decoded)
            runningCrc = WITRNCRC8.update(runningCrc, byte: decoded)
            stage = .readLenHigh

        case .readLenHigh:
            let decoded = raw ^ WITRNCRC8.table[Int(key)]
            expectedLength |= Int(decoded) << 8
            runningCrc = WITRNCRC8.update(runningCrc, byte: decoded)

            guard (1...Self.maxPayloadLength).contains(expectedLength) else {
                reset()
                return
            }
            buffer.removeAll(keepingCapacity: true)
            buffer.reserveCapacity(expectedLength)
            stage = .readPayloadAndCrc

        case .readPayloadAndCrc:
            let decoded = raw ^ WITRNCRC8.table[Int(key)]
            if buffer.count < expectedLength {
                buffer.append(decoded)
                runningCrc = WITRNCRC8.update(runningCrc, byte: decoded)
            } else {
                // Final byte is CRC8
                if decoded == runningCrc {
                    completed.append(Data(buffer))
                }
                reset()
            }
        }
    }
}
