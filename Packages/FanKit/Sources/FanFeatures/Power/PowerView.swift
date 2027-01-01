import FanDesignSystem
import FanDomain
import SwiftUI

public struct PowerView: View {
    @Bindable var store: FanAppStore
    @State private var isTelemetryExpanded = false
    @State private var isCalibrationExpanded = false
    @State private var voltageText = "3.6"
    @State private var capacityMahText = "4778"
    @State private var manualMwhText = "17200"

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    if store.connectionState.isConnected {
                        if store.snapshot.motor?.isBlocked == true {
                            motorStallBanner
                        }
                        batteryHeroCard
                        glanceMetricsRow
                        detailedTelemetryCard
                        calibrationDisclosureCard
                    } else {
                        disconnectedPlaceholder
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }
            .contentMargins(.bottom, 28, for: .scrollContent)
            .refreshable {
                if store.connectionState.isConnected {
                    await store.refreshAll()
                }
            }
            .background(FanColor.canvasBackground.ignoresSafeArea())
            .navigationTitle("电量")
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

    // MARK: - Disconnected State

    private var disconnectedPlaceholder: some View {
        VStack(spacing: 22) {
            Spacer().frame(height: 56)

            ZStack {
                Circle()
                    .fill(FanColor.cardSurface)
                    .frame(width: 112, height: 112)
                    .shadow(color: FanColor.cardShadow, radius: 16, y: 8)
                Image(systemName: "battery.75percent")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(FanColor.textSecondary)
            }

            VStack(spacing: 6) {
                Text("连接风扇后查看电量")
                    .font(.headline)
                    .foregroundStyle(FanColor.textPrimary)
                Text("可实时查看剩余续航、充电状态与能耗")
                    .font(.subheadline)
                    .foregroundStyle(FanColor.textSecondary)
            }

            Button("去连接") {
                FanHaptics.impact(.light)
                store.isScannerPresented = true
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(FanColor.onInkPrimary)
            .padding(.horizontal, 32)
            .frame(height: 46)
            .background(FanColor.inkPrimary)
            .clipShape(Capsule())
            .buttonStyle(TactileScaleButtonStyle())
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Motor Stall Alert

    private var motorStallBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(FanColor.dangerRed)
            Text("检测到扇叶受阻，请检查风口异物")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(FanColor.dangerRed)
            Spacer()
        }
        .padding(14)
        .background(FanColor.dangerRedBg)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Hero Battery Card

    private var batteryHeroCard: some View {
        let effective = store.snapshot.effectiveBatteryPercent
        let pct = effective?.percent ?? 0
        let chargeState = store.snapshot.powerStatus?.chargeState
        let fillColor: Color = {
            if chargeState == .charging { return FanColor.connectedGreen }
            return FanColor.inkPrimary
        }()

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(effective != nil ? "\(Int(pct.rounded()))" : "--")
                            .font(.system(size: 52, weight: .light, design: .rounded).monospacedDigit())
                            .foregroundStyle(FanColor.textPrimary)
                        Text("%")
                            .font(.system(size: 20, weight: .medium, design: .rounded))
                            .foregroundStyle(FanColor.textSecondary)
                    }

                    Text(runtimeSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(FanColor.textSecondary)
                }

                Spacer()

                HStack(spacing: 5) {
                    if chargeState == .charging {
                        Image(systemName: "bolt.fill")
                            .font(.caption2)
                    }
                    Text(humanChargeState(chargeState))
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(chargeState == .charging ? FanColor.connectedGreen : FanColor.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(chargeState == .charging ? FanColor.connectedGreenBg : FanColor.elevatedSurface)
                .clipShape(Capsule())
            }

            // Flagship precision battery bar with subtle quarter benchmarks
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(FanColor.elevatedSurface)

                    Capsule()
                        .fill(fillColor)
                        .frame(width: max(14, geo.size.width * min(1, max(0, pct / 100.0))))
                        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: pct)

                    // Subtle quarter benchmark ticks for instant visual proportion
                    HStack(spacing: 0) {
                        ForEach(1..<4, id: \.self) { _ in
                            Spacer()
                            Rectangle()
                                .fill(FanColor.cardSurface.opacity(0.45))
                                .frame(width: 1, height: 18)
                        }
                        Spacer()
                    }
                }
            }
            .frame(height: 18)

            HStack {
                Text(effective?.sourceLabel ?? "等待设备回传")
                    .font(.caption)
                    .foregroundStyle(FanColor.textTertiary)
                Spacer()
                if let bat = store.snapshot.battery {
                    Text(String(format: "%.2f V · %d mA", bat.voltageV, bat.absoluteCurrentMa))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(FanColor.textTertiary)
                }
            }
        }
        .fanCard(padding: 20, cornerRadius: 24)
    }

    private var runtimeSubtitle: String {
        if store.snapshot.powerStatus?.chargeState == .charging {
            return "正在为内置电池充电"
        }
        if let battery = store.snapshot.battery,
           let minutes = BatteryEstimator.estimatedRuntimeMinutes(
               remainingMwh: battery.remainingMwh,
               voltageMv: battery.voltageMv,
               dischargeCurrentMa: battery.absoluteCurrentMa
           )
        {
            let h = minutes / 60
            let m = minutes % 60
            if h > 0 {
                return m > 0 ? "预计还可用约 \(h) 小时 \(m) 分" : "预计还可用约 \(h) 小时"
            }
            return "预计还可用约 \(m) 分钟"
        }
        return store.snapshot.speedPercent == 0 ? "当前处于静默待机" : "供电运行正常"
    }

    private func humanChargeState(_ state: ChargeState?) -> String {
        switch state {
        case .charging: "充电中"
        case .discharging: "使用中"
        case .idle: store.snapshot.speedPercent > 0 ? "运行中" : "待机"
        default: store.snapshot.speedPercent > 0 ? "运行中" : "待机"
        }
    }

    // MARK: - Unified Architectural 3-Column Metrics Bar

    private var glanceMetricsRow: some View {
        let bat = store.snapshot.battery
        return HStack(spacing: 0) {
            glanceColumn(
                title: "当前功耗",
                value: bat.map { String(format: "%.2f W", $0.powerW) } ?? "--"
            )
            Rectangle()
                .fill(FanColor.borderSubtle)
                .frame(width: 0.75, height: 28)
            glanceColumn(
                title: "电池电压",
                value: bat.map { String(format: "%.2f V", $0.voltageV) } ?? "--"
            )
            Rectangle()
                .fill(FanColor.borderSubtle)
                .frame(width: 0.75, height: 28)
            glanceColumn(
                title: "剩余能量",
                value: formatWhShort(bat?.remainingMwh)
            )
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
        .background(FanColor.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
        )
        .shadow(color: FanColor.cardShadow, radius: 12, y: 5)
    }

    private func glanceColumn(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(FanColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.caption2)
                .foregroundStyle(FanColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Detailed Telemetry (Progressive Disclosure)

    private var detailedTelemetryCard: some View {
        let bat = store.snapshot.battery
        let port = store.snapshot.powerStatus
        let motor = store.snapshot.motor

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                FanHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    isTelemetryExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.subheadline)
                        .foregroundStyle(FanColor.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(FanColor.elevatedSurface)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("详细电参")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("电池、充电口与电机实时数据")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                    }
                    Spacer()
                    Image(systemName: isTelemetryExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(FanColor.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isTelemetryExpanded {
                VStack(alignment: .leading, spacing: 14) {
                    Divider().overlay(FanColor.borderSubtle).padding(.top, 14)

                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabelView("电池")
                        KeyValueRowView(label: "实时电压", value: bat.map { String(format: "%.3f V", $0.voltageV) } ?? "--")
                        KeyValueRowView(label: "实时电流", value: bat.map { "\($0.absoluteCurrentMa) mA" } ?? "--")
                        KeyValueRowView(label: "标称容量", value: formatWh(bat?.capacityMwh))
                        KeyValueRowView(label: "剩余容量", value: formatWh(bat?.remainingMwh))
                        KeyValueRowView(label: "累计放电", value: formatWh(bat?.dischargedMwh))
                        if let baseMv = bat?.noLoadVoltageMv, baseMv > 0 {
                            KeyValueRowView(label: "空载电压", value: String(format: "%.3f V", Double(baseMv) / 1000.0))
                        }
                        if let uvloMv = bat?.undervoltageMv, uvloMv > 0 {
                            KeyValueRowView(label: "保护电压", value: String(format: "%.3f V", Double(uvloMv) / 1000.0))
                        }
                        if let temp = bat?.temperatureC {
                            KeyValueRowView(label: "电芯温度", value: "\(temp) ℃")
                        }
                    }

                    Divider().overlay(FanColor.borderSubtle)

                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabelView("接口")
                        KeyValueRowView(label: "工作状态", value: humanChargeState(port?.chargeState))
                        KeyValueRowView(label: "接口电压", value: port.map { String(format: "%.3f V", $0.vbusV) } ?? "--")
                        if let ma = port?.vbusMa {
                            KeyValueRowView(label: "接口电流", value: "\(ma) mA")
                        }
                    }

                    Divider().overlay(FanColor.borderSubtle)

                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabelView("电机")
                        KeyValueRowView(label: "电机电压", value: motor?.voltageV.map { String(format: "%.3f V", $0) } ?? "--")
                        KeyValueRowView(label: "电机电流", value: motor.map { "\($0.currentMa) mA" } ?? "--")
                        KeyValueRowView(
                            label: "电机功耗",
                            value: motor?.powerW(fallbackBatteryMv: store.snapshot.battery?.voltageMv)
                                .map { String(format: "%.2f W", $0) } ?? "--"
                        )
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    // MARK: - Battery Capacity Calibration (Progressive Disclosure)

    private var calibrationDisclosureCard: some View {
        let computedMwh: Int? = {
            guard let v = Double(voltageText), let mah = Int(capacityMahText) else { return nil }
            return try? FanValidation.calculateCapacityMwh(mah: mah, nominalVoltageV: v)
        }()

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                FanHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    isCalibrationExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "wrench.and.screwdriver")
                        .font(.subheadline)
                        .foregroundStyle(FanColor.textSecondary)
                        .frame(width: 32, height: 32)
                        .background(FanColor.elevatedSurface)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("电量统计与校准")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("更换电池后可重新设置容量或清零统计")
                            .font(.caption)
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

                    HStack(spacing: 10) {
                        Button("刷新数据") {
                            Task { await store.refreshAll() }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FanColor.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(FanColor.elevatedSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .buttonStyle(TactileScaleButtonStyle())

                        Button("重新统计") {
                            Task { await store.clearBatteryStats() }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FanColor.dangerRed)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(FanColor.dangerRedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .buttonStyle(TactileScaleButtonStyle())
                    }

                    Divider().overlay(FanColor.borderSubtle)

                    Text("按电芯参数换算容量")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(FanColor.textSecondary)

                    configInputRow(title: "标称电压 (V)", text: $voltageText)
                    configInputRow(title: "电池容量 (mAh)", text: $capacityMahText)

                    HStack {
                        Text("换算结果")
                            .font(.subheadline)
                            .foregroundStyle(FanColor.textSecondary)
                        Spacer()
                        Text(computedMwh.map { String(format: "%.1f Wh (%d mWh)", Double($0) / 1000.0, $0) } ?? "--")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(FanColor.accent)
                    }

                    Button("填入下方容量") {
                        if let mwh = computedMwh {
                            manualMwhText = "\(mwh)"
                            FanHaptics.selection()
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(FanColor.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(FanColor.elevatedSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .buttonStyle(TactileScaleButtonStyle())

                    configInputRow(title: "写入容量 (mWh)", text: $manualMwhText)

                    Button("写入风扇") {
                        guard let mwh = Int(manualMwhText) else {
                            store.showToast("请输入有效的整数容量", style: .warning)
                            return
                        }
                        Task { await store.setBatteryCapacityMwh(mwh) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(FanColor.onInkPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(FanColor.inkPrimary)
                    .clipShape(Capsule())
                    .buttonStyle(TactileScaleButtonStyle())
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    private func configInputRow(title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(FanColor.textPrimary)
            Spacer()
            TextField("", text: text)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.monospacedDigit())
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(width: 116)
                .background(FanColor.elevatedSurface)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func formatWh(_ mwh: Int?) -> String {
        guard let mwh else { return "--" }
        return String(format: "%.3f Wh", Double(mwh) / 1000.0)
    }

    private func formatWhShort(_ mwh: Int?) -> String {
        guard let mwh else { return "--" }
        return String(format: "%.2f Wh", Double(mwh) / 1000.0)
    }
}
