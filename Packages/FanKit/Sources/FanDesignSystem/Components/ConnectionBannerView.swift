import FanDomain
import SwiftUI

/// Compact, minimalist status pill placed in navigation bars instead of loud full-width banners.
public struct DeviceStatusPill: View {
    let connectionState: ConnectionState
    let deviceName: String
    let isSimulated: Bool
    let onTap: () -> Void
    let onDisconnect: () -> Void

    public init(
        connectionState: ConnectionState,
        deviceName: String,
        isSimulated: Bool,
        onTap: @escaping () -> Void,
        onDisconnect: @escaping () -> Void
    ) {
        self.connectionState = connectionState
        self.deviceName = deviceName
        self.isSimulated = isSimulated
        self.onTap = onTap
        self.onDisconnect = onDisconnect
    }

    public var body: some View {
        if connectionState.isConnected {
            Menu {
                Section(isSimulated ? "当前处于演示模式" : "已连接设备") {
                    Button {
                        onTap()
                    } label: {
                        Label("切换设备", systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button(role: .destructive) {
                        FanHaptics.impact(.light)
                        onDisconnect()
                    } label: {
                        Label("断开连接", systemImage: "bolt.slash")
                    }
                }
            } label: {
                pillContent
            }
            .accessibilityLabel("已连接 \(deviceName)，轻点管理连接")
        } else {
            Button {
                FanHaptics.impact(.light)
                onTap()
            } label: {
                pillContent
            }
            .buttonStyle(TactileScaleButtonStyle(scale: 0.96))
            .accessibilityLabel(labelText)
        }
    }

    private var pillContent: some View {
        HStack(spacing: 6) {
            if connectionState.isConnecting || connectionState == .scanning {
                ProgressView()
                    .controlSize(.mini)
                    .tint(FanColor.accent)
            } else {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
            }

            Text(labelText)
                .font(.footnote.weight(.medium))
                .foregroundStyle(FanColor.textPrimary)
                .lineLimit(1)

            if connectionState.isConnected && isSimulated {
                Text("演示")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FanColor.textSecondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(FanColor.elevatedSurface)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 4)
    }

    private var dotColor: Color {
        switch connectionState {
        case .connected: FanColor.connectedGreen
        case .connecting, .scanning: FanColor.accent
        case .reconnecting: FanColor.warningAmber
        case .failed: FanColor.dangerRed
        case .disconnected: FanColor.textTertiary
        }
    }

    private var labelText: String {
        switch connectionState {
        case .connected:
            return FanColor.cleanDeviceName(deviceName, isSimulated: isSimulated)
        case .scanning:
            return "搜索中"
        case .connecting:
            return "连接中"
        case .reconnecting(let attempt):
            return "重连中(\(attempt))"
        case .failed:
            return "重连风扇"
        case .disconnected:
            return "连接风扇"
        }
    }
}

/// Retained minimal inline connection strip for optional contextual banners.
public struct ConnectionBannerView: View {
    let connectionState: ConnectionState
    let deviceName: String
    let isSimulated: Bool
    let onTapBanner: () -> Void
    let onDisconnect: () -> Void

    public init(
        connectionState: ConnectionState,
        deviceName: String,
        isSimulated: Bool,
        onTapBanner: @escaping () -> Void,
        onDisconnect: @escaping () -> Void
    ) {
        self.connectionState = connectionState
        self.deviceName = deviceName
        self.isSimulated = isSimulated
        self.onTapBanner = onTapBanner
        self.onDisconnect = onDisconnect
    }

    public var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)

            Text(statusText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(FanColor.textPrimary)
                .lineLimit(1)

            if connectionState.isConnected && isSimulated {
                Text("演示")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(FanColor.accentSoft)
                    .foregroundStyle(FanColor.accent)
                    .clipShape(Capsule())
            }

            Spacer()

            if connectionState.isConnected {
                Button("断开") {
                    FanHaptics.impact(.light)
                    onDisconnect()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(FanColor.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(FanColor.elevatedSurface)
                .clipShape(Capsule())
            } else if case .connecting = connectionState {
                ProgressView()
                    .controlSize(.small)
                    .tint(FanColor.accent)
            } else if case .reconnecting = connectionState {
                ProgressView()
                    .controlSize(.small)
                    .tint(FanColor.warningAmber)
            } else {
                Text("连接")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FanColor.accent)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(FanColor.cardSurface)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(FanColor.borderSubtle, lineWidth: 0.75)
        )
        .contentShape(Capsule())
        .onTapGesture {
            if !connectionState.isConnected && !connectionState.isConnecting {
                onTapBanner()
            }
        }
    }

    private var dotColor: Color {
        switch connectionState {
        case .connected: FanColor.connectedGreen
        case .connecting, .scanning: FanColor.accent
        case .reconnecting: FanColor.warningAmber
        case .failed: FanColor.dangerRed
        case .disconnected: FanColor.textTertiary
        }
    }

    private var statusText: String {
        switch connectionState {
        case .connected: "已连接 \(deviceName)"
        case .scanning: "正在寻找附近的风扇…"
        case .connecting(let name, let stage): "正在连接 \(name) · \(stage)"
        case .reconnecting(let attempt): "连接中断，正在第 \(attempt) 次重连…"
        case .failed(let msg): "连接未成功：\(msg)"
        case .disconnected: "尚未连接风扇"
        }
    }
}
