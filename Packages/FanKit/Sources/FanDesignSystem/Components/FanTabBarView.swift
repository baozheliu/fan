import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Bespoke minimalist vector icons optically weight-balanced at 24×24pt (`@3x` template images)
/// for iOS 26 native Liquid Glass `TabView`.
public enum FanTabIcon: Sendable {
    case turbine
    case breeze
    case battery(level: Double)
    case tuner

    #if os(iOS)
    @MainActor
    public var templateImage: Image {
        Image(uiImage: Self.renderUIImage(for: self))
    }

    @MainActor
    private static func renderUIImage(for icon: FanTabIcon) -> UIImage {
        let size = CGSize(width: 24, height: 24)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(UIColor.label.cgColor)
            cg.setFillColor(UIColor.label.cgColor)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            switch icon {
            case .turbine:
                drawTurbine(in: cg, size: size)
            case .breeze:
                drawBreeze(in: cg, size: size)
            case .battery(let level):
                drawBattery(in: cg, size: size, level: level)
            case .tuner:
                drawTuner(in: cg, size: size)
            }
        }
        return img.withRenderingMode(.alwaysTemplate)
    }

    /// Optically airy 3-blade Braun impeller matching the 1.6pt stroke weight of sibling tabs.
    private static func drawTurbine(in cg: CGContext, size: CGSize) {
        let cx = size.width / 2
        let cy = size.height / 2
        let outerR: CGFloat = 9.5

        cg.setLineWidth(1.55)
        cg.strokeEllipse(in: CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2))

        // Three sculpted open-stroke blades for balanced optical ink density
        let bladeR: CGFloat = 7.3
        for i in 0..<3 {
            cg.saveGState()
            cg.translateBy(x: cx, y: cy)
            cg.rotate(by: CGFloat(i) * (2.0 * .pi / 3.0) - .pi / 12.0)

            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0.0, y: -2.0))
            path.addCurve(
                to: CGPoint(x: 1.8, y: -bladeR),
                control1: CGPoint(x: -3.2, y: -bladeR * 0.48),
                control2: CGPoint(x: -1.8, y: -bladeR * 0.98)
            )
            path.addCurve(
                to: CGPoint(x: 1.5, y: -1.4),
                control1: CGPoint(x: 4.1, y: -bladeR * 0.78),
                control2: CGPoint(x: 3.0, y: -bladeR * 0.30)
            )
            path.closeSubpath()

            cg.setLineWidth(1.35)
            cg.addPath(path)
            cg.strokePath()
            cg.restoreGState()
        }

        // Precision center hub dot
        let hubR: CGFloat = 1.9
        cg.fillEllipse(in: CGRect(x: cx - hubR, y: cy - hubR, width: hubR * 2, height: hubR * 2))
    }

    private static func drawBreeze(in cg: CGContext, size: CGSize) {
        let w = size.width
        let h = size.height
        cg.setLineWidth(1.6)

        let top = CGMutablePath()
        top.move(to: CGPoint(x: w * 0.14, y: h * 0.38))
        top.addCurve(
            to: CGPoint(x: w * 0.79, y: h * 0.35),
            control1: CGPoint(x: w * 0.36, y: h * 0.16),
            control2: CGPoint(x: w * 0.56, y: h * 0.50)
        )
        top.addCurve(
            to: CGPoint(x: w * 0.72, y: h * 0.21),
            control1: CGPoint(x: w * 0.89, y: h * 0.29),
            control2: CGPoint(x: w * 0.83, y: h * 0.18)
        )
        cg.addPath(top)
        cg.strokePath()

        let bottom = CGMutablePath()
        bottom.move(to: CGPoint(x: w * 0.18, y: h * 0.67))
        bottom.addCurve(
            to: CGPoint(x: w * 0.84, y: h * 0.64),
            control1: CGPoint(x: w * 0.42, y: h * 0.49),
            control2: CGPoint(x: w * 0.62, y: h * 0.81)
        )
        bottom.addCurve(
            to: CGPoint(x: w * 0.77, y: h * 0.80),
            control1: CGPoint(x: w * 0.93, y: h * 0.71),
            control2: CGPoint(x: w * 0.87, y: h * 0.83)
        )
        cg.addPath(bottom)
        cg.strokePath()
    }

    private static func drawBattery(in cg: CGContext, size: CGSize, level: Double) {
        let w = size.width
        let h = size.height
        let bodyW: CGFloat = 17.4
        let bodyH: CGFloat = 11.2
        let bodyX: CGFloat = (w - bodyW - 2.6) / 2.0
        let bodyY: CGFloat = (h - bodyH) / 2.0
        let bodyRect = CGRect(x: bodyX, y: bodyY, width: bodyW, height: bodyH)

        cg.setLineWidth(1.55)
        let outline = UIBezierPath(roundedRect: bodyRect, cornerRadius: 3.4)
        cg.addPath(outline.cgPath)
        cg.strokePath()

        let nubRect = CGRect(x: bodyRect.maxX + 1.6, y: h / 2 - 2.1, width: 1.6, height: 4.2)
        let nubPath = UIBezierPath(roundedRect: nubRect, cornerRadius: 0.8)
        cg.addPath(nubPath.cgPath)
        cg.fillPath()

        let clamped = min(1.0, max(0.14, level))
        let inset: CGFloat = 2.8
        let maxFillW = bodyW - inset * 2
        let fillRect = CGRect(
            x: bodyRect.minX + inset,
            y: bodyRect.minY + inset,
            width: maxFillW * clamped,
            height: bodyH - inset * 2
        )
        let fillPath = UIBezierPath(roundedRect: fillRect, cornerRadius: 1.3)
        cg.addPath(fillPath.cgPath)
        cg.fillPath()
    }

    private static func drawTuner(in cg: CGContext, size: CGSize) {
        let w = size.width
        let h = size.height
        let left: CGFloat = 3.5
        let right: CGFloat = w - 3.5
        let topY: CGFloat = h * 0.34
        let botY: CGFloat = h * 0.66
        let knobR: CGFloat = 2.7

        let topKnobX: CGFloat = w * 0.64
        let botKnobX: CGFloat = w * 0.36

        cg.setLineWidth(1.6)
        cg.move(to: CGPoint(x: left, y: topY))
        cg.addLine(to: CGPoint(x: topKnobX - knobR - 0.6, y: topY))
        cg.move(to: CGPoint(x: topKnobX + knobR + 0.6, y: topY))
        cg.addLine(to: CGPoint(x: right, y: topY))
        cg.strokePath()
        cg.strokeEllipse(in: CGRect(x: topKnobX - knobR, y: topY - knobR, width: knobR * 2, height: knobR * 2))

        cg.move(to: CGPoint(x: left, y: botY))
        cg.addLine(to: CGPoint(x: botKnobX - knobR - 0.6, y: botY))
        cg.move(to: CGPoint(x: botKnobX + knobR + 0.6, y: botY))
        cg.addLine(to: CGPoint(x: right, y: botY))
        cg.strokePath()
        cg.strokeEllipse(in: CGRect(x: botKnobX - knobR, y: botY - knobR, width: knobR * 2, height: knobR * 2))
    }
    #else
    public var templateImage: Image {
        switch self {
        case .turbine: Image(systemName: "fan")
        case .breeze: Image(systemName: "wind")
        case .battery: Image(systemName: "battery.75percent")
        case .tuner: Image(systemName: "slider.horizontal.3")
        }
    }
    #endif
}
