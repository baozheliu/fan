import Foundation

public enum WindCurveBoundsMode: String, Sendable, CaseIterable, Codable, Identifiable {
    case clip = "削波"
    case scale = "等比缩放"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .clip: "超出上下限的值会被截断到边界"
        case .scale: "整条曲线按比例缩放到上下限范围内"
        }
    }
}

public enum WindCurvePresetStyle: String, Sendable, CaseIterable, Codable, Identifiable {
    case strong = "强劲"
    case balanced = "平衡"
    case gentle = "温柔"
    case custom = "自定义"

    public var id: String { rawValue }

    public var defaultConfig: WindCurveGeneratorConfig {
        switch self {
        case .strong:
            return WindCurveGeneratorConfig(
                style: .strong,
                baseIntensity: 68,
                amplitude: 26,
                frequency: 4,
                jitter: 6,
                gustStrength: 18
            )
        case .balanced:
            return WindCurveGeneratorConfig(
                style: .balanced,
                baseIntensity: 50,
                amplitude: 22,
                frequency: 3,
                jitter: 4,
                gustStrength: 10
            )
        case .gentle:
            return WindCurveGeneratorConfig(
                style: .gentle,
                baseIntensity: 30,
                amplitude: 14,
                frequency: 2,
                jitter: 3,
                gustStrength: 6
            )
        case .custom:
            return WindCurveGeneratorConfig(
                style: .custom,
                baseIntensity: 50,
                amplitude: 22,
                frequency: 3,
                jitter: 4,
                gustStrength: 10
            )
        }
    }
}

public struct WindCurveGeneratorConfig: Sendable, Equatable, Codable {
    public var style: WindCurvePresetStyle
    public var pointCount: Int
    public var totalSeconds: Int
    public var upperBound: Int
    public var lowerBound: Int
    public var boundsMode: WindCurveBoundsMode
    public var baseIntensity: Double
    public var amplitude: Double
    public var frequency: Double
    public var jitter: Double
    public var gustStrength: Double

    public init(
        style: WindCurvePresetStyle = .balanced,
        pointCount: Int = 128,
        totalSeconds: Int = 256,
        upperBound: Int = 100,
        lowerBound: Int = 1,
        boundsMode: WindCurveBoundsMode = .clip,
        baseIntensity: Double = 50,
        amplitude: Double = 22,
        frequency: Double = 3,
        jitter: Double = 4,
        gustStrength: Double = 10
    ) {
        self.style = style
        self.pointCount = pointCount
        self.totalSeconds = totalSeconds
        self.upperBound = upperBound
        self.lowerBound = lowerBound
        self.boundsMode = boundsMode
        self.baseIntensity = baseIntensity
        self.amplitude = amplitude
        self.frequency = frequency
        self.jitter = jitter
        self.gustStrength = gustStrength
    }
}

public struct NaturalWindCurve: Sendable, Equatable, Codable {
    public static let standardPointCount = 128

    public var points: [Int]
    public var totalSeconds: Int

    public init(points: [Int], totalSeconds: Int = 256) {
        self.points = points.map { min(100, max(0, $0)) }
        self.totalSeconds = max(1, totalSeconds)
    }

    public var averageIntensity: Int {
        guard !points.isEmpty else { return 0 }
        let sum = points.reduce(0, +)
        return Int((Double(sum) / Double(points.count)).rounded())
    }

    public var formattedDuration: String {
        let m = totalSeconds / 60
        let s = totalSeconds % 60
        if m > 0 {
            return s > 0 ? "\(m)min \(s)s" : "\(m)min"
        }
        return "\(s)s"
    }

    public static var defaultBalanced: NaturalWindCurve {
        CurveGenerator.generate(config: WindCurvePresetStyle.balanced.defaultConfig, seed: 2026)
    }
}

/// Sendable DTO for persisted wind curves (decoupled from SwiftData @Model).
public struct SavedWindCurve: Sendable, Equatable, Identifiable, Codable {
    public let id: UUID
    public var name: String
    public var points: [Int]
    public var totalSeconds: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        points: [Int],
        totalSeconds: Int = 256,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.points = points
        self.totalSeconds = totalSeconds
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var asNaturalWindCurve: NaturalWindCurve {
        NaturalWindCurve(points: points, totalSeconds: totalSeconds)
    }
}
