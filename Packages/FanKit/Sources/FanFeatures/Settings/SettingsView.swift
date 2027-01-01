import FanDesignSystem
import FanDomain
import SwiftUI

public struct SettingsView: View {
    @Bindable var store: FanAppStore
    @State private var isCalibrationExpanded = false
    @Namespace private var gearDownNamespace

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    if store.connectionState.isConnected {
                        deviceInfoHeaderCard
                        sleepAndConnectionCard
                        hardwareBehaviorCard
                        if store.snapshot.capabilities.supportsSpeedCalibration {
                            speedCalibrationDisclosureCard
                        }
                    }

                    appAndDiagnosticsCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }
            .contentMargins(.bottom, 28, for: .scrollContent)
            .background(FanColor.canvasBackground.ignoresSafeArea())
            .navigationTitle("设置")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    DeviceStatusPill(
                        connectionState: store.connectionState,
                        deviceName: store.snapshot.deviceName,
                        isSimulated: store.snapshot.isSimulated,
                        onTap: { store.isScannerPresented = true },
                        onDisconnect: { Task { await store.disconnect(userInitiated: true) } }
                    )
                }
            }
        }
    }

    // MARK: - Device Identity Summary

    private var deviceInfoHeaderCard: some View {
        let displayName = FanColor.cleanDeviceName(store.snapshot.deviceName, isSimulated: store.snapshot.isSimulated)
        return HStack(spacing: 14) {
            Image(systemName: "fan")
                .font(.title2.weight(.ultraLight))
                .foregroundStyle(FanColor.textPrimary)
                .frame(width: 46, height: 46)
                .background(FanColor.elevatedSurface)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(displayName)
                        .font(.headline)
                        .foregroundStyle(FanColor.textPrimary)
                    if store.snapshot.isSimulated {
                        Text("演示设备")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(FanColor.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(FanColor.elevatedSurface)
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: 8) {
                    if let fw = store.snapshot.firmwareVersion {
                        Text("固件 \(fw.displayTag)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(FanColor.textSecondary)
                    }
                    if let sn = store.snapshot.shortSerialNumber {
                        Text("编号 \(sn)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(FanColor.textTertiary)
                    }
                }
            }

            Spacer()

            if let eff = store.snapshot.effectiveBatteryPercent {
                Text("\(Int(eff.percent.rounded()))%")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(FanColor.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(FanColor.elevatedSurface)
                    .clipShape(Capsule())
            }
        }
        .fanCard(padding: 16, cornerRadius: 22)
    }

    // MARK: - Sleep & Bluetooth Keep-Alive

    private var sleepAndConnectionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabelView("连接与休眠")

            Toggle(isOn: Binding(
                get: { store.isAlwaysOnBluetoothEnabled },
                set: { alwaysOn in
                    Task { await store.setShutdownDelay(alwaysOn ? 0 : 300) }
                }
            )) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("停转后保持连接")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FanColor.textPrimary)
                    Text(store.isAlwaysOnBluetoothEnabled
                         ? "风扇停转后不会自动关机，可随时手机唤醒，自然风支持 0% 停顿"
                         : "风扇停转一段时间后自动休眠省电，需按机身键重新唤醒")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                }
            }
            .tint(FanColor.inkPrimary)

            Divider().overlay(FanColor.borderSubtle)

            ExpandableDurationControl(
                title: "无操作自动休眠",
                subtitle: "风扇停转后等待多久休眠（0 表示永不休眠）",
                currentSeconds: store.snapshot.shutdownDelaySeconds,
                maxSeconds: 3600,
                zeroLabel: "永不休眠",
                presets: [
                    .init(label: "不休眠", seconds: 0),
                    .init(label: "30 秒", seconds: 30),
                    .init(label: "1 分钟", seconds: 60),
                    .init(label: "5 分钟", seconds: 300),
                    .init(label: "10 分钟", seconds: 600),
                    .init(label: "30 分钟", seconds: 1800),
                ],
                onCommitSeconds: { seconds in
                    Task { await store.setShutdownDelay(seconds) }
                }
            )
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    // MARK: - Hardware Behavior, Eco & Broadcast

    private var hardwareBehaviorCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabelView("机身偏好")

            VStack(alignment: .leading, spacing: 10) {
                Text("机身减挡键作用")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(FanColor.textPrimary)

                HStack(spacing: 4) {
                    ForEach(GearDownMode.allCases, id: \.self) { mode in
                        let isSelected = store.snapshot.gearDownMode == mode
                        Button {
                            Task { await store.setGearDownMode(mode) }
                        } label: {
                            Text(mode == .stepDown ? "逐级降挡" : "一键关机")
                                .font(.footnote.weight(isSelected ? .semibold : .medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .foregroundStyle(isSelected ? FanColor.textPrimary : FanColor.textSecondary)
                                .background {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(FanColor.cardSurface)
                                            .shadow(color: FanColor.cardShadow, radius: 4, y: 1)
                                            .matchedGeometryEffect(id: "gearDownSeg", in: gearDownNamespace)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(FanColor.elevatedSurface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: store.snapshot.gearDownMode)
            }

            if store.snapshot.capabilities.supportsEcoMode {
                Divider().overlay(FanColor.borderSubtle)

                Toggle(isOn: Binding(
                    get: { store.snapshot.isEcoModeOn },
                    set: { enabled in Task { await store.setEcoMode(enabled) } }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("节能续航")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("电量偏低时自动柔和降速，延长使用时间（不影响极速风）")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                    }
                }
                .tint(FanColor.inkPrimary)
            }

            if store.snapshot.capabilities.supportsBleSn {
                Divider().overlay(FanColor.borderSubtle)

                Toggle(isOn: Binding(
                    get: { store.snapshot.isBleSnBroadcastOn ?? false },
                    set: { enabled in Task { await store.setBleSnBroadcast(enabled) } }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("蓝牙名显示编号")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("开启后搜索设备时附带机身编号，方便区分多台风扇")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                    }
                }
                .tint(FanColor.inkPrimary)
            }
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    // MARK: - Collapsible Gear Speed Calibration

    private var speedCalibrationDisclosureCard: some View {
        let gearLabels = ["微风", "柔风", "清风", "强风"]
        let summaryText = store.draftSpeedCalibration.map { "\($0)%" }.joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                FanHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    isCalibrationExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("自定义各挡风力")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(FanColor.textPrimary)
                            if store.hasUnsavedCalibrationChanges {
                                Text("未保存")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(FanColor.textSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(FanColor.elevatedSurface)
                                    .clipShape(Capsule())
                            }
                        }
                        Text(summaryText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(FanColor.textSecondary)
                    }
                    Spacer()
                    Image(systemName: isCalibrationExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(FanColor.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isCalibrationExpanded {
                VStack(alignment: .leading, spacing: 14) {
                    Divider().overlay(FanColor.borderSubtle).padding(.top, 14)

                    Text("调整 1–4 挡的默认风速，需从低到高排列")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)

                    ForEach(0..<4, id: \.self) { idx in
                        let val = idx < store.draftSpeedCalibration.count ? store.draftSpeedCalibration[idx] : 25
                        let tone = FanColor.gearAccent(idx + 1)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(idx + 1) 挡")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(FanColor.textPrimary)
                                Text(gearLabels[idx])
                                    .font(.caption)
                                    .foregroundStyle(FanColor.textSecondary)
                                Spacer()
                                Text("\(val)%")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(FanColor.textPrimary)
                            }

                            Slider(
                                value: Binding(
                                    get: { Double(val) },
                                    set: { store.updateDraftCalibration(gearIndex: idx, value: Int($0.rounded())) }
                                ),
                                in: 1...100,
                                step: 1
                            )
                            .tint(tone)
                        }
                    }

                    HStack(spacing: 10) {
                        Button("恢复默认") {
                            FanHaptics.selection()
                            store.resetDraftCalibrationToDefaults()
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FanColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(FanColor.elevatedSurface)
                        .clipShape(Capsule())
                        .buttonStyle(TactileScaleButtonStyle())

                        Button("保存风力") {
                            Task { await store.saveSpeedCalibration() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FanColor.onInkPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(FanColor.inkPrimary)
                        .clipShape(Capsule())
                        .buttonStyle(TactileScaleButtonStyle())
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    // MARK: - General & Diagnostics

    private var appAndDiagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabelView("通用与调试")

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("运行模式")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FanColor.textPrimary)
                    Text(store.isUsingSimulatedClient ? "正在使用虚拟演示风扇" : "正在连接真实蓝牙风扇")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                }
                Spacer()
                Button(store.isUsingSimulatedClient ? "切回真机" : "体验演示") {
                    FanHaptics.selection()
                    Task {
                        if store.isUsingSimulatedClient {
                            await store.switchToLiveBluetoothMode()
                            store.isScannerPresented = true
                        } else {
                            await store.switchToSimulatedModeAndConnect()
                        }
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(FanColor.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(FanColor.elevatedSurface)
                .clipShape(Capsule())
                .buttonStyle(TactileScaleButtonStyle())
            }

            Divider().overlay(FanColor.borderSubtle)

            NavigationLink {
                BLEDiagnosticsView(store: store)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("蓝牙通信日志")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("查看原始数据记录，用于排查连接异常")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FanColor.textTertiary)
                }
                .padding(.vertical, 2)
            }
            .buttonStyle(.plain)

            Divider().overlay(FanColor.borderSubtle)

            KeyValueRowView(label: "版本", value: "1.0.0")
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }
}
