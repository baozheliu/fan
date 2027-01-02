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
    /// Warm alabaster paper in Light Mode; deep warm-slate obsidian in Dark Mode.
    public static let canvasBackground = Color.adaptive(
        light: (0.961, 0.961, 0.949, 1.0), // #F5F5F2
        dark:  (0.071, 0.071, 0.082, 1.0)  // #121215
    )

    /// Slightly lifted surface for bottom sheets so modals separate crisply from the backdrop.
    public static let sheetBackground = Color.adaptive(
        light: (0.965, 0.965, 0.953, 1.0), // #F6F6F3
        dark:  (0.090, 0.094, 0.110, 1.0)  // #17181C
    )

    /// Pure porcelain card surface in Light Mode; warm anodized graphite in Dark Mode.
    public static let cardSurface = Color.adaptive(
        light: (1.000, 1.000, 1.000, 1.0), // #FFFFFF
        dark:  (0.122, 0.125, 0.149, 1.0)  // #1F2026
    )

    /// Soft recessed mineral stone for tracks, wells, and subtle pills.
    public static let elevatedSurface = Color.adaptive(
        light: (0.933, 0.933, 0.918, 1.0), // #EEEEEA
        dark:  (0.176, 0.180, 0.212, 1.0)  // #2D2E36
    )

    /// Quiet recessed surface for unselected home control tiles (borderless tonal step below active cards).
    public static let tileInactiveSurface = Color.adaptive(
        light: (0.935, 0.935, 0.920, 1.0), // #EEEEB / warm stone
        dark:  (0.106, 0.108, 0.122, 1.0)  // #1B1B1F
    )

    /// Recessed instrument well placed inside a `cardSurface` (darker than card in BOTH Light & Dark modes).
    public static let recessedWellSurface = Color.adaptive(
        light: (0.945, 0.945, 0.933, 1.0), // #F1F1EE
        dark:  (0.082, 0.084, 0.098, 1.0)  // #151519
    )

    /// Elevated flat solid surface for active home control tiles (pure porcelain in Light / lifted warm graphite in Dark).
    /// Zero gradients, zero heavy black bricks, zero obvious borders.
    public static let tileActiveSurface = Color.adaptive(
        light: (1.000, 1.000, 1.000, 1.0), // #FFFFFF
        dark:  (0.157, 0.161, 0.184, 1.0)  // #28292F
    )

    /// Whisper-quiet neutral hairline border (used sparingly only where surface contrast needs a hint).
    public static let borderSubtle = Color.adaptive(
        light: (0.080, 0.080, 0.090, 0.045),
        dark:  (1.000, 1.000, 1.000, 0.065)
    )

    /// Primary ink for active controls, dial arc, waveforms, and unified focal icon badges.
    public static let inkPrimary = Color.adaptive(
        light: (0.118, 0.122, 0.133, 1.0), // #1E1F22 soft warm charcoal
        dark:  (0.922, 0.918, 0.898, 1.0)  // #EBEAE5 warm platinum
    )

    /// High-contrast foreground placed on top of `inkPrimary`.
    public static let onInkPrimary = Color.adaptive(
        light: (0.992, 0.992, 0.988, 1.0),
        dark:  (0.086, 0.090, 0.102, 1.0)
    )

    /// Native iOS HIG semantic systemGreen — strictly flat solid, automatically calibrated for Light, Dark, and High Contrast.
    public static let chargingSage: Color = {
        #if os(iOS)
        Color(UIColor.systemGreen)
        #elseif os(macOS)
        Color(NSColor.systemGreen)
        #else
        Color.green
        #endif
    }()

    public static let chargingBadgeBg = Color.adaptive(
        light: (0.204, 0.780, 0.349, 0.12), // systemGreen 12%
        dark:  (0.188, 0.820, 0.345, 0.16)  // systemGreen dark 16%
    )

    /// Flat solid architectural graphite/platinum for non-charging battery bar (zero gradient, zero harsh pitch black).
    public static let barDischargingFill = Color.adaptive(
        light: (0.235, 0.243, 0.267, 1.0), // #3C3E44
        dark:  (0.847, 0.843, 0.824, 1.0)  // #D8D7D2
    )

    /// Primary interactive accent — strictly monochromatic charcoal / warm white (zero light blue).
    public static let accent = inkPrimary

    public static let accentSoft = Color.adaptive(
        light: (0.094, 0.094, 0.102, 0.075),
        dark:  (0.957, 0.957, 0.949, 0.120)
    )

    /// Native iOS HIG systemGreen for connected indicator dots (unified with charging green).
    public static let connectedGreen = chargingSage

    public static let connectedGreenBg = chargingBadgeBg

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
