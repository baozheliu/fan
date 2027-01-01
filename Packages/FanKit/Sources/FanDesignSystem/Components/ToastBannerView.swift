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

public struct ToastBannerView: View {
    let toast: FanToast

    public init(toast: FanToast) {
        self.toast = toast
    }

    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accentColor)
            Text(toast.message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(FanColor.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(FanColor.cardSurface)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(accentColor.opacity(0.28), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.12), radius: 16, y: 8)
    }

    private var iconName: String {
        switch toast.style {
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.circle.fill"
        case .error: "xmark.circle.fill"
        }
    }

    private var accentColor: Color {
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
                    .foregroundStyle(FanColor.warningAmber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(FanColor.warningAmberBg)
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
