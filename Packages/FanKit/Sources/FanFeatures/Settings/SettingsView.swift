import FanDesignSystem
import FanDomain
import SwiftUI

public struct SettingsView: View {
    @Bindable var store: FanAppStore
    @State private var isCalibrationExpanded = true
    @State private var isLiveAuditionEnabled = true
    @Namespace private var gearDownNamespace

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    if store.connectionState.isConnected {
                        // Group 1: Wind & Tactile Feel
                        if store.snapshot.capabilities.supportsSpeedCalibration {
                            speedCalibrationDisclosureCard
                        }
                        buttonAndPowerCard
                    }

                    // Group 3: Device Info & Diagnostics (BLE Diagnostics preserved directly here)
                    deviceAndDiagnosticsCard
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

    // MARK: - Group 1: Interactive 4-Pillar Wind Equalizer

    private var speedCalibrationDisclosureCard: some View {
        let summaryText = store.draftSpeedCalibration.map { "\($0)%" }.joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    FanHaptics.selection()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                        isCalibrationExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 12) {
                        HStack(alignment: .bottom, spacing: 2.5) {
                            ForEach(0..<4, id: \.self) { idx in
                                let val = idx < store.draftSpeedCalibration.count ? store.draftSpeedCalibration[idx] : 25
                                Capsule()
                                    .fill(FanColor.gearAccent(idx + 1))
                                    .frame(width: 3.5, height: max(5, CGFloat(val) / 100.0 * 18))
                            }
                        }
                        .frame(width: 34, height: 34)
                        .background(FanColor.elevatedSurface)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("各挡风力阶梯")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(FanColor.textPrimary)
                                if store.isSyncingCalibration {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(FanColor.inkPrimary)
                                }
                            }
                            Text(summaryText)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(FanColor.textSecondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isCalibrationExpanded {
                    Button {
                        FanHaptics.selection()
                        isLiveAuditionEnabled.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isLiveAuditionEnabled ? "wind" : "speaker.slash")
                                .font(.system(size: 10, weight: .semibold))
                            Text(isLiveAuditionEnabled ? "实时试风" : "静音")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(isLiveAuditionEnabled ? FanColor.onInkPrimary : FanColor.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(isLiveAuditionEnabled ? FanColor.inkPrimary : FanColor.elevatedSurface)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(TactileScaleButtonStyle())
                } else {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(FanColor.textTertiary)
                }
            }

            if isCalibrationExpanded {
                VStack(alignment: .leading, spacing: 14) {
                    Divider().overlay(FanColor.borderSubtle).padding(.top, 14)

                    GearEqualizerStageView(
                        speeds: store.draftSpeedCalibration,
                        currentGear: store.snapshot.matchedActiveGear,
                        isConnected: store.connectionState.isConnected,
                        isLiveAuditionEnabled: isLiveAuditionEnabled,
                        onUpdateSpeeds: { updated in
                            store.updateDraftCalibrationAll(updated)
                        },
                        onCommitSpeeds: { finalSpeeds, releasedGear in
                            store.commitSpeedCalibrationAutomatically(
                                finalSpeeds,
                                auditionedGear: isLiveAuditionEnabled ? releasedGear : nil
                            )
                        },
                        onAuditionSpeed: { gear, speed in
                            Task { await store.auditionCalibrationGear(gear, speed: speed) }
                        }
                    )

                    let defaultSpeeds = store.snapshot.isCompatMode ? [30, 50, 70, 100] : [25, 40, 60, 100]
                    let isDefault = store.draftSpeedCalibration == defaultSpeeds
                    HStack {
                        Spacer()
                        Button {
                            FanHaptics.selection()
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
                                store.resetCalibrationToDefaultsAndSave()
                            }
                        } label: {
                            Label("恢复默认", systemImage: "arrow.counterclockwise")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(isDefault ? FanColor.textTertiary : FanColor.textSecondary)
                                .padding(.horizontal, 14)
                                .frame(height: 32)
                                .background(FanColor.elevatedSurface.opacity(isDefault ? 0.45 : 0.9))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(TactileScaleButtonStyle())
                        .disabled(isDefault)
                        Spacer()
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    // MARK: - Group 2: Unified Sleep, Button Behavior & Eco

    private var buttonAndPowerCard: some View {
        let isAlwaysOn = store.isAlwaysOnBluetoothEnabled
        let sleepSubtitle = isAlwaysOn
            ? "蓝牙常连"
            : "停转 \(ExpandableDurationControl.formatHumanDuration(store.snapshot.shutdownDelaySeconds))后断蓝牙"

        return VStack(alignment: .leading, spacing: 14) {
            SectionLabelView("蓝牙与机身")

            // Unified Bluetooth Auto-Sleep Control
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isAlwaysOn ? "dot.radiowaves.left.and.right" : "moon.zzz")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FanColor.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(FanColor.elevatedSurface)
                    .clipShape(Circle())
                    .padding(.top, 2)

                ExpandableDurationControl(
                    title: "蓝牙自动休眠",
                    subtitle: sleepSubtitle,
                    currentSeconds: store.snapshot.shutdownDelaySeconds,
                    maxSeconds: 3600,
                    zeroLabel: "永不断开",
                    zeroTickLabel: "常连",
                    onCommitSeconds: { seconds in
                        Task { await store.setShutdownDelay(seconds) }
                    }
                )
            }

            Divider().overlay(FanColor.borderSubtle)

            // Hardware "-" Button Action with Graphical Sequence Cue
            VStack(alignment: .leading, spacing: 10) {
                Text("按机身「-」键时")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(FanColor.textPrimary)

                HStack(spacing: 4) {
                    ForEach(GearDownMode.allCases, id: \.self) { mode in
                        let isSelected = store.snapshot.gearDownMode == mode
                        Button {
                            Task { await store.setGearDownMode(mode) }
                        } label: {
                            HStack(spacing: 7) {
                                if mode == .stepDown {
                                    // Bespoke descending 3-step micro-glyph
                                    HStack(alignment: .bottom, spacing: 2) {
                                        Capsule().frame(width: 2.2, height: 11)
                                        Capsule().frame(width: 2.2, height: 7.5)
                                        Capsule().frame(width: 2.2, height: 4)
                                    }
                                    .opacity(isSelected ? 0.9 : 0.55)
                                } else {
                                    Image(systemName: "power")
                                        .font(.system(size: 11, weight: .semibold))
                                        .opacity(isSelected ? 0.9 : 0.55)
                                }
                                Text(mode == .stepDown ? "逐级减挡" : "直接关机")
                                    .font(.footnote.weight(isSelected ? .semibold : .medium))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text("节能续航")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("低电自动降速，延长续航")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                    }
                }
                .tint(FanColor.inkPrimary)
            }
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    // MARK: - Group 3: Device Details & Diagnostics (BLE Diagnostics Preserved Directly)

    private var deviceAndDiagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabelView("设备与调试")

            if store.connectionState.isConnected && store.snapshot.capabilities.supportsBleSn {
                Toggle(isOn: Binding(
                    get: { store.snapshot.isBleSnBroadcastOn ?? false },
                    set: { enabled in Task { await store.setBleSnBroadcast(enabled) } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("蓝牙名显示编号")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("蓝牙名附带机身编号")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                    }
                }
                .tint(FanColor.inkPrimary)

                Divider().overlay(FanColor.borderSubtle)
            }

            NavigationLink {
                BLEDiagnosticsView(store: store)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("蓝牙通信日志")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("查看蓝牙原始通信数据")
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

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("运行模式")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FanColor.textPrimary)
                    Text(store.isUsingSimulatedClient ? "虚拟演示风扇" : "真实蓝牙设备")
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

            if store.connectionState.isConnected {
                let fwText = store.snapshot.firmwareVersion?.displayTag ?? "--"
                let snText = store.snapshot.shortSerialNumber.map { " · #\($0)" } ?? ""
                KeyValueRowView(label: "设备固件", value: "\(fwText)\(snText)")
            }

            KeyValueRowView(label: "应用版本", value: "1.0.0")
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }
}
