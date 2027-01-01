import FanDesignSystem
import FanDomain
import SwiftUI

public struct DeviceScannerSheet: View {
    @Bindable var store: FanAppStore
    @Environment(\.dismiss) private var dismiss

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    adapterBanner

                    if store.adapterState == .poweredOn {
                        scanActionButton
                    }

                    deviceListSection
                    virtualDemoCard
                }
                .padding(20)
            }
            .background(FanColor.canvasBackground.ignoresSafeArea())
            .navigationTitle("连接风扇")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        Task { await store.stopScanning() }
                        dismiss()
                    }
                }
            }
            .task {
                if store.adapterState == .poweredOn {
                    await store.startScanning()
                }
            }
            .onDisappear {
                Task { await store.stopScanning() }
            }
        }
    }

    @ViewBuilder
    private var adapterBanner: some View {
        if store.adapterState != .poweredOn {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .foregroundStyle(FanColor.warningAmber)
                    Text(store.adapterState.statusMessage)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FanColor.textPrimary)
                }

                #if os(iOS)
                if store.adapterState == .unauthorized,
                   let settingsURL = URL(string: UIApplication.openSettingsURLString)
                {
                    Button("前往系统设置开启蓝牙") {
                        UIApplication.shared.open(settingsURL)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(FanColor.accent)
                }
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fanCard(padding: 16, cornerRadius: 18)
        }
    }

    private var scanActionButton: some View {
        let isScanning: Bool = {
            if case .scanning = store.connectionState { return true }
            return false
        }()

        return Button {
            FanHaptics.selection()
            Task {
                if isScanning {
                    await store.stopScanning()
                } else {
                    await store.startScanning()
                }
            }
        } label: {
            HStack(spacing: 8) {
                if isScanning {
                    ProgressView()
                        .tint(FanColor.onInkPrimary)
                        .controlSize(.small)
                    Text("正在搜索附近风扇…")
                } else {
                    Image(systemName: "dot.radiowaves.left.and.right")
                    Text("重新搜索")
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(FanColor.onInkPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(FanColor.inkPrimary)
            .clipShape(Capsule())
        }
        .buttonStyle(TactileScaleButtonStyle())
    }

    private var deviceListSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabelView("附近的设备")

            if store.discoveredDevices.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "fan")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(FanColor.textTertiary)
                    Text("暂未发现风扇")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FanColor.textSecondary)
                    Text("请确认风扇已开机，且未在手机系统蓝牙中手动配对")
                        .font(.caption)
                        .foregroundStyle(FanColor.textTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .fanCard(padding: 16, cornerRadius: 20)
            } else {
                VStack(spacing: 10) {
                    ForEach(store.discoveredDevices) { device in
                        Button {
                            FanHaptics.impact(.light)
                            store.beginConnect(to: device)
                            dismiss()
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "fan")
                                    .font(.title3.weight(.light))
                                    .foregroundStyle(FanColor.textPrimary)
                                    .frame(width: 42, height: 42)
                                    .background(FanColor.elevatedSurface)
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(device.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(FanColor.textPrimary)
                                    Text(signalQualityText(rssi: device.rssi))
                                        .font(.caption)
                                        .foregroundStyle(FanColor.textSecondary)
                                }

                                Spacer()

                                Text("连接")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FanColor.onInkPrimary)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(FanColor.inkPrimary)
                                    .clipShape(Capsule())
                            }
                            .contentShape(Rectangle())
                            .fanCard(padding: 14, cornerRadius: 18)
                        }
                        .buttonStyle(TactileScaleButtonStyle())
                    }
                }
            }
        }
    }

    private func signalQualityText(rssi: Int) -> String {
        if rssi >= -60 { return "信号很近 · \(rssi) dBm" }
        if rssi >= -78 { return "信号良好 · \(rssi) dBm" }
        return "信号较弱 · \(rssi) dBm"
    }

    private var virtualDemoCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabelView("没有风扇在身边？")

            HStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.headline)
                    .foregroundStyle(FanColor.textPrimary)
                    .frame(width: 42, height: 42)
                    .background(FanColor.elevatedSurface)
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text("虚拟演示风扇")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FanColor.textPrimary)
                    Text("完整体验调速、手绘自然风与电量显示")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                }

                Spacer()

                Button("体验") {
                    FanHaptics.selection()
                    Task {
                        await store.switchToSimulatedModeAndConnect()
                        dismiss()
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(FanColor.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(FanColor.elevatedSurface)
                .clipShape(Capsule())
                .buttonStyle(TactileScaleButtonStyle())
            }
            .fanCard(padding: 14, cornerRadius: 18)
        }
    }
}
