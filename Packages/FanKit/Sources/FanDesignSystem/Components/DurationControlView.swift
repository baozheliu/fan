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

/// Clean expandable duration control powered purely by the momentum-inertia precision tick ruler.
public struct ExpandableDurationControl: View {
    let title: String
    let subtitle: String?
    let currentSeconds: Int
    let maxSeconds: Int
    let zeroLabel: String
    let zeroTickLabel: String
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
        zeroTickLabel: String = "常连",
        presets: [DurationPreset] = [],
        onCommitSeconds: @escaping (Int) -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.currentSeconds = currentSeconds
        self.maxSeconds = maxSeconds
        self.zeroLabel = zeroLabel
        self.zeroTickLabel = zeroTickLabel
        self.presets = presets
        self.onCommitSeconds = onCommitSeconds
        self._draftSeconds = State(initialValue: Double(currentSeconds))
    }

    public var body: some View {
        let stepSeconds: Double = maxSeconds >= 1800 ? 30 : 10
        let displayedSec = isExpanded ? Int(draftSeconds.rounded()) : currentSeconds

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
                        Text(displayedSec == 0 ? zeroLabel : Self.formatHumanDuration(displayedSec))
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .foregroundStyle(displayedSec > 0 ? FanColor.textPrimary : FanColor.textSecondary)
                            .contentTransition(.numericText())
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
                TactileScaleRulerView(
                    value: $draftSeconds,
                    range: 0...Double(maxSeconds),
                    step: stepSeconds,
                    majorInterval: 4,
                    tickSpacing: 11,
                    labelFormatter: { sec in
                        let s = Int(sec.rounded())
                        if s == 0 { return zeroTickLabel }
                        if s >= 60 { return "\(s / 60)m" }
                        return "\(s)s"
                    },
                    onCommit: { finalVal in
                        onCommitSeconds(Int(finalVal.rounded()))
                    }
                )
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onChange(of: currentSeconds) { _, newValue in
            draftSeconds = Double(newValue)
        }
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
