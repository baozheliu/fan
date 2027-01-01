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

// MARK: - Nordic Ceramic & Air Design Tokens

public enum FanColor {
    /// Warm mineral alabaster in Light Mode; pure matte obsidian charcoal in Dark Mode.
    public static let canvasBackground = Color.adaptive(
        light: (0.961, 0.961, 0.949, 1.0), // #F5F5F2
        dark:  (0.067, 0.067, 0.075, 1.0)  // #111113
    )

    /// Crisp porcelain surface in Light Mode; elevated matte slate in Dark Mode.
    public static let cardSurface = Color.adaptive(
        light: (1.000, 1.000, 1.000, 1.0), // #FFFFFF
        dark:  (0.110, 0.114, 0.125, 1.0)  // #1C1D20
    )

    /// Soft recessed mist for pills, wells, and tracks.
    public static let elevatedSurface = Color.adaptive(
        light: (0.933, 0.933, 0.914, 1.0), // #EEEE E9
        dark:  (0.157, 0.161, 0.176, 1.0)  // #28292D
    )

    /// Hairline structural border.
    public static let borderSubtle = Color.adaptive(
        light: (0.086, 0.090, 0.102, 0.065),
        dark:  (1.000, 1.000, 1.000, 0.085)
    )

    /// Primary ink for active solid controls and hero numerals.
    public static let inkPrimary = Color.adaptive(
        light: (0.098, 0.106, 0.122, 1.0), // #191B1F
        dark:  (0.957, 0.957, 0.945, 1.0)  // #F4F4F1
    )

    /// Foreground color placed on top of `inkPrimary`.
    public static let onInkPrimary = Color.adaptive(
        light: (0.988, 0.988, 0.980, 1.0),
        dark:  (0.086, 0.090, 0.102, 1.0)
    )

    /// Architectural Nordic Wind Blue — calm, airy, high contrast.
    public static let accent = Color.adaptive(
        light: (0.145, 0.435, 0.620, 1.0), // #256F9E
        dark:  (0.380, 0.675, 0.855, 1.0)  // #61ACDA
    )

    public static let accentSoft = Color.adaptive(
        light: (0.145, 0.435, 0.620, 0.11),
        dark:  (0.380, 0.675, 0.855, 0.16)
    )

    /// Botanical Sage for Natural Wind & Connected state.
    public static let connectedGreen = Color.adaptive(
        light: (0.165, 0.545, 0.415, 1.0), // #2A8B6A
        dark:  (0.335, 0.745, 0.588, 1.0)  // #55BE96
    )

    public static let connectedGreenBg = Color.adaptive(
        light: (0.165, 0.545, 0.415, 0.10),
        dark:  (0.335, 0.745, 0.588, 0.15)
    )

    /// Warm Ochre for gentle warnings / standby reminders.
    public static let warningAmber = Color.adaptive(
        light: (0.760, 0.480, 0.095, 1.0), // #C27A18
        dark:  (0.925, 0.675, 0.285, 1.0)  // #ECAC49
    )

    public static let warningAmberBg = Color.adaptive(
        light: (0.760, 0.480, 0.095, 0.11),
        dark:  (0.925, 0.675, 0.285, 0.16)
    )

    /// Braun-inspired Signal Terracotta for Turbo / Destructive alerts.
    public static let dangerRed = Color.adaptive(
        light: (0.835, 0.285, 0.195, 1.0), // #D54932
        dark:  (0.945, 0.420, 0.325, 1.0)  // #F16B53
    )

    public static let dangerRedBg = Color.adaptive(
        light: (0.835, 0.285, 0.195, 0.11),
        dark:  (0.945, 0.420, 0.325, 0.16)
    )

    /// Sage breeze accent for natural wind waveform.
    public static let curveGreen = connectedGreen

    /// Text hierarchy (>= 4.5:1 WCAG AA in both themes).
    public static let textPrimary = Color.adaptive(
        light: (0.098, 0.106, 0.122, 1.0), // #191B1F
        dark:  (0.953, 0.953, 0.941, 1.0)  // #F3F3F0
    )

    public static let textSecondary = Color.adaptive(
        light: (0.365, 0.384, 0.416, 1.0), // #5D626A
        dark:  (0.640, 0.655, 0.685, 1.0)  // #A3A7AF
    )

    public static let textTertiary = Color.adaptive(
        light: (0.525, 0.545, 0.576, 1.0), // #868B93
        dark:  (0.455, 0.470, 0.502, 1.0)  // #747880
    )

    /// Subtle diffused surface shadow (visible mainly in Light Mode).
    public static let cardShadow = Color.adaptive(
        light: (0.086, 0.090, 0.102, 0.048),
        dark:  (0.000, 0.000, 0.000, 0.220)
    )

    public static func gearAccent(_ gear: Int) -> Color {
        switch gear {
        case 1: Color.adaptive(light: (0.165, 0.545, 0.415, 1.0), dark: (0.335, 0.745, 0.588, 1.0))
        case 2: accent
        case 3: warningAmber
        case 4: dangerRed
        default: accent
        }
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
                    .strokeBorder(FanColor.borderSubtle, lineWidth: 0.75)
            )
            .shadow(color: FanColor.cardShadow, radius: 14, x: 0, y: 6)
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

    public init(scale: CGFloat = 0.97) {
        self.scale = scale
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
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
