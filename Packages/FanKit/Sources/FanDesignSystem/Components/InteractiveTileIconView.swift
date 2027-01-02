import SwiftUI

/// Physical motion personality for interactive card icons.
/// Strictly one-shot on state transition (never distracting endless loops),
/// honoring Accessibility Reduce Motion.
public enum TileIconMotion: Sendable {
    /// Organic breeze nudge (Natural Wind, Summer Breeze).
    case breeze
    /// Crisp upward kinetic thrust (Turbo Wind).
    case thrust
    /// Mechanical watch-crown detent tick (Timer).
    case detent
    /// Celestial symbol morph with gentle tilt settle (Night Dim, Sleep).
    case celestial
    /// Gentle botanical flutter (Eco Mode, Forest Breeze).
    case organic
    /// Clean wireless pulse morph (Always-On Bluetooth).
    case signal
    /// Tactile hardware switch morph (Body `-` button mode).
    case mechanical
    /// Quiet static icon for informational navigation tiles (Battery, Live Power).
    case none
}

/// Unified 36pt circular monochrome card icon badge with restrained, physically grounded
/// one-shot micro-animations when activated or switched.
public struct InteractiveTileIconView: View {
    let icon: String
    let isActive: Bool
    let motion: TileIconMotion

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activationCount = 0
    @State private var kickAngle: Double = 0
    @State private var kickOffsetX: CGFloat = 0
    @State private var badgeScale: CGFloat = 1.0

    public init(icon: String, isActive: Bool, motion: TileIconMotion) {
        self.icon = icon
        self.isActive = isActive
        self.motion = motion
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(isActive ? FanColor.inkPrimary : FanColor.cardSurface)
                .scaleEffect(badgeScale)

            symbolView
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isActive ? FanColor.onInkPrimary : FanColor.textSecondary)
                .rotationEffect(.degrees(kickAngle))
                .offset(x: kickOffsetX)
        }
        .frame(width: 36, height: 36)
        .onChange(of: isActive) { oldValue, newValue in
            guard !reduceMotion, motion != .none else { return }
            if newValue && !oldValue {
                triggerActivationMicroMotion()
            } else if !newValue && oldValue && motion == .celestial {
                // Gentle sunrise settle when turning Night Dim off
                kickAngle = -24
                withAnimation(.spring(response: 0.44, dampingFraction: 0.68)) {
                    kickAngle = 0
                }
            }
        }
        .onChange(of: icon) { _, _ in
            guard !reduceMotion, motion == .mechanical || motion == .signal else { return }
            badgeScale = 0.90
            withAnimation(.spring(response: 0.30, dampingFraction: 0.62)) {
                badgeScale = 1.0
            }
        }
    }

    @ViewBuilder
    private var symbolView: some View {
        let base = Image(systemName: icon)
            .contentTransition(.symbolEffect(.replace.downUp))

        if reduceMotion || motion == .none {
            base
        } else {
            switch motion {
            case .breeze:
                if #available(iOS 18.0, macOS 15.0, *) {
                    base.symbolEffect(.wiggle.right.byLayer, value: activationCount)
                } else {
                    base.symbolEffect(.bounce.byLayer, value: activationCount)
                }
            case .thrust:
                base.symbolEffect(.bounce.up.byLayer, value: activationCount)
            case .detent:
                base.symbolEffect(.bounce, value: activationCount)
            case .celestial:
                base.symbolEffect(.bounce.down, value: activationCount)
            case .organic:
                if #available(iOS 18.0, macOS 15.0, *) {
                    base.symbolEffect(.wiggle.byLayer, value: activationCount)
                } else {
                    base.symbolEffect(.bounce.byLayer, value: activationCount)
                }
            case .signal:
                base.symbolEffect(.bounce.byLayer, value: activationCount)
            case .mechanical:
                base.symbolEffect(.bounce, value: activationCount)
            case .none:
                base
            }
        }
    }

    private func triggerActivationMicroMotion() {
        activationCount += 1

        // Subtle tactile badge press-and-bloom spring
        badgeScale = 0.88
        withAnimation(.spring(response: 0.32, dampingFraction: 0.60)) {
            badgeScale = 1.0
        }

        // Physical choreography tailored to each icon's meaning
        switch motion {
        case .breeze:
            kickOffsetX = -3.0
            withAnimation(.spring(response: 0.42, dampingFraction: 0.58)) {
                kickOffsetX = 0
            }
        case .detent:
            kickAngle = -18
            withAnimation(.spring(response: 0.36, dampingFraction: 0.58)) {
                kickAngle = 0
            }
        case .celestial:
            kickAngle = 20
            withAnimation(.spring(response: 0.44, dampingFraction: 0.62)) {
                kickAngle = 0
            }
        case .organic:
            kickAngle = -14
            withAnimation(.spring(response: 0.42, dampingFraction: 0.56)) {
                kickAngle = 0
            }
        case .thrust, .signal, .mechanical, .none:
            break
        }
    }
}
