import FanDomain
import SwiftUI

public struct DurationPreset: Sendable, Identifiable, Equatable {
    public let id: String
    public let label: String
    public let seconds: Int
    public let isIncremental: Bool

    public init(label: String, seconds: Int, isIncremental: Bool = false) {
        self.id = "\(label)_\(seconds)_\(isIncremental)"
        self.label = label
        self.seconds = seconds
        self.isIncremental = isIncremental
    }
}

/// Clean expandable duration picker with preset pills, continuous slider, and gentle stepping.
public struct ExpandableDurationControl: View {
    let title: String
    let subtitle: String?
    let currentSeconds: Int
    let maxSeconds: Int
    let zeroLabel: String
    let presets: [DurationPreset]
    let onCommitSeconds: (Int) -> Void

    @State private var isExpanded = false
    @State private var draftSeconds: Double = 0

    public init(
        title: String,
        subtitle: String? = nil,
        currentSeconds: Int,
        maxSeconds: Int,
        zeroLabel: String = "关闭",
        presets: [DurationPreset],
        onCommitSeconds: @escaping (Int) -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.currentSeconds = currentSeconds
        self.maxSeconds = maxSeconds
        self.zeroLabel = zeroLabel
        self.presets = presets
        self.onCommitSeconds = onCommitSeconds
        self._draftSeconds = State(initialValue: Double(currentSeconds))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                FanHaptics.selection()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                        if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(FanColor.textSecondary)
                        }
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Text(currentSeconds == 0 ? zeroLabel : Self.formatHumanDuration(currentSeconds))
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .foregroundStyle(currentSeconds > 0 ? FanColor.accent : FanColor.textSecondary)
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(FanColor.textTertiary)
                    }
                }
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 8)], spacing: 8) {
                        ForEach(presets) { preset in
                            let isSelected = !preset.isIncremental && Int(draftSeconds.rounded()) == preset.seconds
                            Button {
                                FanHaptics.selection()
                                let next: Int
                                if preset.seconds == 0 && !preset.isIncremental {
                                    next = 0
                                } else if preset.isIncremental {
                                    next = min(maxSeconds, max(0, Int(draftSeconds.rounded()) + preset.seconds))
                                } else {
                                    next = min(maxSeconds, max(0, preset.seconds))
                                }
                                draftSeconds = Double(next)
                                onCommitSeconds(next)
                            } label: {
                                Text(preset.label)
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: 36)
                                    .background(isSelected ? FanColor.inkPrimary : FanColor.elevatedSurface)
                                    .foregroundStyle(isSelected ? FanColor.onInkPrimary : FanColor.textPrimary)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(TactileScaleButtonStyle())
                        }
                    }

                    Slider(
                        value: $draftSeconds,
                        in: 0...Double(maxSeconds),
                        step: maxSeconds > 1200 ? 60 : 5
                    ) { editing in
                        if !editing {
                            onCommitSeconds(Int(draftSeconds.rounded()))
                        }
                    }
                    .tint(FanColor.accent)

                    HStack(spacing: 8) {
                        stepButton("-30秒", delta: -30)
                        stepButton("-10秒", delta: -10)
                        Spacer()
                        Text(Int(draftSeconds.rounded()) == 0 ? zeroLabel : Self.formatHumanDuration(Int(draftSeconds.rounded())))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(FanColor.textPrimary)
                        Spacer()
                        stepButton("+10秒", delta: 10)
                        stepButton("+30秒", delta: 30)
                    }
                }
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onChange(of: currentSeconds) { _, newValue in
            draftSeconds = Double(newValue)
        }
    }

    private func stepButton(_ label: String, delta: Int) -> some View {
        Button {
            FanHaptics.selection()
            let next = min(maxSeconds, max(0, Int(draftSeconds.rounded()) + delta))
            draftSeconds = Double(next)
            onCommitSeconds(next)
        } label: {
            Text(label)
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(FanColor.textSecondary)
                .padding(.horizontal, 10)
                .frame(minHeight: 32)
                .background(FanColor.elevatedSurface)
                .clipShape(Capsule())
        }
        .buttonStyle(TactileScaleButtonStyle())
    }

    public static func formatHumanDuration(_ seconds: Int) -> String {
        guard seconds > 0 else { return "0 秒" }
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return m > 0 ? "\(h) 小时 \(m) 分" : "\(h) 小时"
        }
        if m > 0 {
            return s > 0 ? "\(m) 分 \(s) 秒" : "\(m) 分钟"
        }
        return "\(s) 秒"
    }
}
