import FanDesignSystem
import FanDomain
import SwiftUI

public struct SettingsView: View {
    @Bindable var store: FanAppStore

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    if store.connectionState.isConnected {
                        deviceInfoHeaderCard
                        sleepAndConnectionCard
                        if store.snapshot.capabilities.supportsSpeedCalibration {
                            speedCalibrationCard
                        }
                        hardwareBehaviorCard
                    }

                    appAndDiagnosticsCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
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
        HStack(spacing: 14) {
            Image(systemName: "fan")
                .font(.title2.weight(.light))
                .foregroundStyle(FanColor.textPrimary)
                .frame(width: 48, height: 48)
                .background(FanColor.elevatedSurface)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(store.snapshot.deviceName)
                    .font(.headline)
                    .foregroundStyle(FanColor.textPrimary)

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
                         ? "风扇停转后不会自动关机，可随时用手机唤醒，自然风也可设到 0% 停顿"
                         : "风扇停转一段时间后自动休眠省电，需要按机身键重新唤醒")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                }
            }
            .tint(FanColor.accent)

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

    // MARK: - Gear Speed Calibration

    private var speedCalibrationCard: some View {
        let gearLabels = ["微风", "柔风", "清风", "强风"]
        return VStack(alignment: .leading, spacing: 14) {
            SectionLabelView("自定义各挡风力", badge: store.hasUnsavedCalibrationChanges ? "未保存" : nil)

            Text("按个人喜好调整 1–4 挡的默认风速，需从低到高排列")
                .font(.caption)
                .foregroundStyle(FanColor.textSecondary)

            ForEach(0..<4, id: \.self) { idx in
                let val = idx < store.draftSpeedCalibration.count ? store.draftSpeedCalibration[idx] : 25
                let color = FanColor.gearAccent(idx + 1)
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
                            .foregroundStyle(color)
                    }

                    Slider(
                        value: Binding(
                            get: { Double(val) },
                            set: { store.updateDraftCalibration(gearIndex: idx, value: Int($0.rounded())) }
                        ),
                        in: 1...100,
                        step: 1
                    )
                    .tint(color)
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
        .fanCard(padding: 18, cornerRadius: 22)
    }

    // MARK: - Hardware Behavior, Eco & Broadcast

    private var hardwareBehaviorCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabelView("机身偏好")

            VStack(alignment: .leading, spacing: 8) {
                Text("机身减挡键作用")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(FanColor.textPrimary)
                HStack(spacing: 8) {
                    ForEach(GearDownMode.allCases, id: \.self) { mode in
                        let isSelected = store.snapshot.gearDownMode == mode
                        Button {
                            Task { await store.setGearDownMode(mode) }
                        } label: {
                            Text(mode == .stepDown ? "逐级降挡" : "一键关机")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(isSelected ? FanColor.inkPrimary : FanColor.elevatedSurface)
                                .foregroundStyle(isSelected ? FanColor.onInkPrimary : FanColor.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(TactileScaleButtonStyle())
                    }
                }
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
                .tint(FanColor.accent)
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
                .tint(FanColor.accent)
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
                .foregroundStyle(FanColor.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(FanColor.accentSoft)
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
