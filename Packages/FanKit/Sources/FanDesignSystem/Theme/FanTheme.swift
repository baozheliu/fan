import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Adaptive Color Helper

private extension Color {
    static func adaptive(light: (Double, Double, Double, Double), dark: (Double, Double, Double, Double)) -> Color {
        #if os(iOS)
        Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
        #elseif os(macOS)
        Color(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
        #else
        Color(red: light.0, green: light.1, blue: light.2, opacity: light.3)
        #endif
    }
}

// MARK: - Pure Monochrome Architectural Design System
// Warm mineral paper / porcelain in Light Mode; matte obsidian / charcoal in Dark Mode.
// Zero decorative blues or harsh reds — hierarchy comes strictly from tone, typography, light, and space.

public enum FanColor {
    /// Warm alabaster paper in Light Mode; matte obsidian in Dark Mode.
    public static let canvasBackground = Color.adaptive(
        light: (0.965, 0.965, 0.957, 1.0), // #F6F6F4
        dark:  (0.063, 0.063, 0.067, 1.0)  // #101011
    )

    /// Pure porcelain card surface in Light Mode; elevated matte charcoal in Dark Mode.
    public static let cardSurface = Color.adaptive(
        light: (1.000, 1.000, 1.000, 1.0), // #FFFFFF
        dark:  (0.114, 0.114, 0.122, 1.0)  // #1D1D1F
    )

    /// Soft recessed stone for tracks, wells, and subtle pills.
    public static let elevatedSurface = Color.adaptive(
        light: (0.937, 0.937, 0.925, 1.0), // #EFEFEC
        dark:  (0.169, 0.169, 0.180, 1.0)  // #2B2B2E
    )

    /// Whisper-quiet neutral hairline border.
    public static let borderSubtle = Color.adaptive(
        light: (0.080, 0.080, 0.090, 0.055),
        dark:  (1.000, 1.000, 1.000, 0.075)
    )

    /// Primary ink for active controls, dial arc, waveforms, and inverted surfaces.
    public static let inkPrimary = Color.adaptive(
        light: (0.094, 0.094, 0.102, 1.0), // #18181A
        dark:  (0.957, 0.957, 0.949, 1.0)  // #F4F4F2
    )

    /// High-contrast foreground placed on top of `inkPrimary`.
    public static let onInkPrimary = Color.adaptive(
        light: (0.992, 0.992, 0.988, 1.0),
        dark:  (0.082, 0.082, 0.090, 1.0)
    )

    /// Primary interactive accent — strictly monochromatic charcoal / warm white (zero light blue).
    public static let accent = inkPrimary

    public static let accentSoft = Color.adaptive(
        light: (0.094, 0.094, 0.102, 0.075),
        dark:  (0.957, 0.957, 0.949, 0.120)
    )

    /// Subtle muted sage reserved exclusively for tiny 6pt connected/charging indicator dots.
    public static let connectedGreen = Color.adaptive(
        light: (0.235, 0.490, 0.396, 1.0), // #3C7D65
        dark:  (0.408, 0.675, 0.569, 1.0)  // #68AC91
    )

    public static let connectedGreenBg = Color.adaptive(
        light: (0.235, 0.490, 0.396, 0.09),
        dark:  (0.408, 0.675, 0.569, 0.14)
    )

    /// Quiet neutral-warm stone for subtle advisories (no loud orange).
    public static let warningAmber = Color.adaptive(
        light: (0.490, 0.415, 0.310, 1.0),
        dark:  (0.745, 0.665, 0.545, 1.0)
    )

    public static let warningAmberBg = Color.adaptive(
        light: (0.490, 0.415, 0.310, 0.09),
        dark:  (0.745, 0.665, 0.545, 0.14)
    )

    /// Restrained muted clay strictly for critical hardware fault text / destructive confirmation (never dark red fill).
    public static let dangerRed = Color.adaptive(
        light: (0.640, 0.295, 0.265, 1.0),
        dark:  (0.830, 0.470, 0.435, 1.0)
    )

    public static let dangerRedBg = Color.adaptive(
        light: (0.640, 0.295, 0.265, 0.09),
        dark:  (0.830, 0.470, 0.435, 0.14)
    )

    /// Monochromatic architectural graphite for natural wind waveform.
    public static let curveGreen = inkPrimary

    /// High-contrast monochrome typographic hierarchy (WCAG AAA/AA in both themes).
    public static let textPrimary = Color.adaptive(
        light: (0.094, 0.094, 0.102, 1.0), // #18181A
        dark:  (0.957, 0.957, 0.949, 1.0)  // #F4F4F2
    )

    public static let textSecondary = Color.adaptive(
        light: (0.392, 0.392, 0.412, 1.0), // #646469
        dark:  (0.620, 0.620, 0.645, 1.0)  // #9E9EA4
    )

    public static let textTertiary = Color.adaptive(
        light: (0.555, 0.555, 0.575, 1.0), // #8E8E93
        dark:  (0.440, 0.440, 0.465, 1.0)  // #707077
    )

    /// Soft architectural surface shadow.
    public static let cardShadow = Color.adaptive(
        light: (0.060, 0.060, 0.070, 0.038),
        dark:  (0.000, 0.000, 0.000, 0.260)
    )

    /// Pure monochrome tonal steps for 1–4 gear sliders.
    public static func gearAccent(_ gear: Int) -> Color {
        switch gear {
        case 1: inkPrimary.opacity(0.48)
        case 2: inkPrimary.opacity(0.66)
        case 3: inkPrimary.opacity(0.84)
        case 4: inkPrimary
        default: inkPrimary
        }
    }

    /// Cleans simulated suffix from raw device names for calm UI display.
    public static func cleanDeviceName(_ raw: String, isSimulated: Bool) -> String {
        guard isSimulated else { return raw }
        return raw
            .replacingOccurrences(of: " (虚拟演示)", with: "")
            .replacingOccurrences(of: "(虚拟演示)", with: "")
            .trimmingCharacters(in: .whitespaces)
    }
}

public enum FanRadius {
    public static let small: CGFloat = 12
    public static let medium: CGFloat = 16
    public static let card: CGFloat = 24
    public static let pill: CGFloat = 999
}

public enum FanSpacing {
    public static let xs: CGFloat = 6
    public static let sm: CGFloat = 10
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 22
    public static let xl: CGFloat = 28
}

public struct FanCardModifier: ViewModifier {
    let padding: CGFloat
    let cornerRadius: CGFloat

    public init(padding: CGFloat = 18, cornerRadius: CGFloat = FanRadius.card) {
        self.padding = padding
        self.cornerRadius = cornerRadius
    }

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(FanColor.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
            )
            .shadow(color: FanColor.cardShadow, radius: 14, x: 0, y: 5)
    }
}

public extension View {
    func fanCard(padding: CGFloat = 18, cornerRadius: CGFloat = FanRadius.card) -> some View {
        modifier(FanCardModifier(padding: padding, cornerRadius: cornerRadius))
    }
}

/// Gentle tactile press effect without shifting layout bounds.
public struct TactileScaleButtonStyle: ButtonStyle {
    let scale: CGFloat

    public init(scale: CGFloat = 0.965) {
        self.scale = scale
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.90 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

@MainActor
public enum FanHaptics {
    #if os(iOS)
    private static let selectionGenerator: UISelectionFeedbackGenerator = {
        let g = UISelectionFeedbackGenerator()
        g.prepare()
        return g
    }()
    private static let lightGenerator: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .light)
        g.prepare()
        return g
    }()
    private static let mediumGenerator: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .medium)
        g.prepare()
        return g
    }()
    private static let rigidGenerator: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .rigid)
        g.prepare()
        return g
    }()
    private static let notifyGenerator: UINotificationFeedbackGenerator = {
        let g = UINotificationFeedbackGenerator()
        g.prepare()
        return g
    }()
    #endif

    public static func selection() {
        #if os(iOS)
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
        #endif
    }

    public static func impact(_ style: ImpactStyle = .light) {
        #if os(iOS)
        switch style {
        case .light:
            lightGenerator.impactOccurred()
            lightGenerator.prepare()
        case .medium:
            mediumGenerator.impactOccurred()
            mediumGenerator.prepare()
        case .rigid:
            rigidGenerator.impactOccurred()
            rigidGenerator.prepare()
        }
        #endif
    }

    public static func notify(_ kind: NotifyKind) {
        #if os(iOS)
        switch kind {
        case .success: notifyGenerator.notificationOccurred(.success)
        case .warning: notifyGenerator.notificationOccurred(.warning)
        case .error: notifyGenerator.notificationOccurred(.error)
        }
        notifyGenerator.prepare()
        #endif
    }

    public enum ImpactStyle: Sendable {
        case light, medium, rigid
    }

    public enum NotifyKind: Sendable {
        case success, warning, error
    }
}
