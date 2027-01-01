import SwiftUI

public struct FanToast: Sendable, Equatable, Identifiable {
    public enum Style: Sendable, Equatable {
        case info
        case success
        case warning
        case error
    }

    public let id = UUID()
    public let message: String
    public let style: Style

    public init(message: String, style: Style = .info) {
        self.message = message
        self.style = style
    }
}

/// Minimalist ceramic floating toast — zero colored border, crisp monochrome legibility.
public struct ToastBannerView: View {
    let toast: FanToast

    public init(toast: FanToast) {
        self.toast = toast
    }

    public var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
            Text(toast.message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(FanColor.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .background(FanColor.cardSurface.opacity(0.75))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(FanColor.borderSubtle, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.10), radius: 16, y: 8)
    }

    private var dotColor: Color {
        switch toast.style {
        case .info: FanColor.accent
        case .success: FanColor.connectedGreen
        case .warning: FanColor.warningAmber
        case .error: FanColor.dangerRed
        }
    }
}

public struct SectionLabelView: View {
    let title: String
    let badge: String?

    public init(_ title: String, badge: String? = nil) {
        self.title = title
        self.badge = badge
    }

    public var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(FanColor.textSecondary)
                .tracking(0.3)

            if let badge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(FanColor.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(FanColor.elevatedSurface)
                    .clipShape(Capsule())
            }
            Spacer()
        }
    }
}

public struct KeyValueRowView: View {
    let label: String
    let value: String
    let highlightValue: Bool

    public init(label: String, value: String, highlightValue: Bool = false) {
        self.label = label
        self.value = value
        self.highlightValue = highlightValue
    }

    public var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(FanColor.textSecondary)
            Spacer()
            if highlightValue {
                Text(value)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(FanColor.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(FanColor.accentSoft)
                    .clipShape(Capsule())
            } else {
                Text(value)
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(FanColor.textPrimary)
            }
        }
        .padding(.vertical, 5)
    }
}
