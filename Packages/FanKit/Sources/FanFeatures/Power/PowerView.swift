import FanDesignSystem
import FanDomain
import SwiftUI

public struct PowerView: View {
    @Bindable var store: FanAppStore
    @Namespace private var voltageNamespace

    @State private var showEnergyDetail = false
    @State private var selectedNode: PowerTopologyNode = .battery
    @State private var isCalibrationExpanded = false
    @State private var nominalVoltage: Double = 3.6
    @State private var capacityMah: Double = 4800
    @State private var isManualMahAlertPresented = false
    @State private var manualMahInput = "4800"
    @State private var isManualMwhAlertPresented = false
    @State private var manualMwhInput = "17200"

    private let nominalVoltages: [Double] = [3.6, 3.7, 3.85]

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        if store.connectionState.isConnected {
                            if store.snapshot.motor?.isBlocked == true {
                                motorStallBanner
                            }
                            batteryHeroCard
                            powerFlowTelemetryCard
                            calibratorCard
                                .id("calibratorCard")
                        } else {
                            disconnectedPlaceholder
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                }
                .contentMargins(.bottom, 28, for: .scrollContent)
                #if DEBUG
                .task {
                    if ProcessInfo.processInfo.arguments.contains("--expand-calibrator") {
                        isCalibrationExpanded = true
                        try? await Task.sleep(for: .milliseconds(900))
                        withAnimation(.none) {
                            proxy.scrollTo("calibratorCard", anchor: .top)
                        }
                    }
                }
                #endif
            }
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
            .alert("输入电芯容量 (mAh)", isPresented: $isManualMahAlertPresented) {
                TextField("如 4778", text: $manualMahInput)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
                Button("取消", role: .cancel) {}
                Button("确定") {
                    if let val = Double(manualMahInput), val >= 500, val <= 30_000 {
                        capacityMah = val
                    }
                }
            }
            .alert("直接写入能量 (mWh)", isPresented: $isManualMwhAlertPresented) {
                TextField("如 17200", text: $manualMwhInput)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
                Button("取消", role: .cancel) {}
                Button("写入") {
                    guard let mwh = Int(manualMwhInput) else {
                        store.showToast("请输入有效整数", style: .warning)
                        return
                    }
                    Task { await store.setBatteryCapacityMwh(mwh) }
                }
            }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--expand-calibrator") {
                    isCalibrationExpanded = true
                }
            }
            #endif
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
                Text("未连接风扇")
                    .font(.headline)
                    .foregroundStyle(FanColor.textPrimary)
                Text("连接后查看电量与能耗")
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
            Text("扇叶受阻，请检查风口")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(FanColor.dangerRed)
            Spacer()
        }
        .padding(14)
        .background(FanColor.dangerRedBg)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 1. Interactive Tap-to-Flip Energy Chamber Hero Card (Cohesive Monochrome Charging)

    private var batteryHeroCard: some View {
        let effective = store.snapshot.effectiveBatteryPercent
        let pct = effective?.percent ?? 0
        let chargeState = store.snapshot.powerStatus?.chargeState
        let isCharging = chargeState == .charging
        let isActiveLoad = store.snapshot.speedPercent > 0 || (store.snapshot.battery?.absoluteCurrentMa ?? 0) > 30
        let bat = store.snapshot.battery

        return Button {
            FanHaptics.selection()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                showEnergyDetail.toggle()
            }
        } label: {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        if showEnergyDetail, let rem = bat?.remainingMwh {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(String(format: "%.2f", Double(rem) / 1000.0))
                                    .font(.system(size: 46, weight: .ultraLight, design: .rounded).monospacedDigit())
                                    .foregroundStyle(FanColor.textPrimary)
                                Text("Wh")
                                    .font(.system(size: 18, weight: .regular, design: .rounded))
                                    .foregroundStyle(FanColor.textSecondary)
                            }
                            Text("标称 \(formatWhShort(bat?.capacityMwh)) · 已放 \(formatWhShort(bat?.dischargedMwh))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(FanColor.textSecondary)
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(effective != nil ? "\(Int(pct.rounded()))" : "--")
                                    .font(.system(size: 52, weight: .ultraLight, design: .rounded).monospacedDigit())
                                    .foregroundStyle(FanColor.textPrimary)
                                Text("%")
                                    .font(.system(size: 20, weight: .light, design: .rounded))
                                    .foregroundStyle(FanColor.textSecondary)
                            }
                            Text(runtimeSubtitle)
                                .font(.subheadline)
                                .foregroundStyle(FanColor.textSecondary)
                        }
                    }

                    Spacer()

                    // Clean borderless Mineral Sage charging badge (zero gradient, zero heavy border)
                    HStack(spacing: 5) {
                        if isCharging {
                            Image(systemName: "bolt.fill")
                                .font(.caption2)
                        }
                        Text(humanChargeState(chargeState))
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(isCharging ? FanColor.chargingSage : FanColor.textSecondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(isCharging ? FanColor.chargingBadgeBg : FanColor.elevatedSurface)
                    .clipShape(Capsule())
                }

                EnergyChamberBarView(
                    percent: pct,
                    isCharging: isCharging,
                    isActiveLoad: isActiveLoad
                )

                HStack(spacing: 0) {
                    chamberStat(label: isCharging ? "电芯充入" : "电芯输出", value: bat.map { String(format: "%.2f W", $0.powerW) } ?? "--")
                    Rectangle().fill(FanColor.borderSubtle).frame(width: 0.75, height: 22)
                    chamberStat(label: "电芯电压", value: bat.map { String(format: "%.2f V", $0.voltageV) } ?? "--")
                    Rectangle().fill(FanColor.borderSubtle).frame(width: 0.75, height: 22)
                    chamberStat(label: "电芯电流", value: bat.map { "\($0.absoluteCurrentMa) mA" } ?? "--")
                }
                .padding(.top, 2)
            }
            .fanCard(padding: 20, cornerRadius: 24)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("轻点切换电量百分比与能量瓦时视图")
    }

    private func chamberStat(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(FanColor.textPrimary)
                .lineLimit(1)
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(FanColor.textTertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var runtimeSubtitle: String {
        if store.snapshot.powerStatus?.chargeState == .charging {
            return "充电中"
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
                return m > 0 ? "续航约 \(h) 小时 \(m) 分" : "续航约 \(h) 小时"
            }
            return "续航约 \(m) 分钟"
        }
        return store.snapshot.speedPercent == 0 ? "待机" : "运行中"
    }

    private func humanChargeState(_ state: ChargeState?) -> String {
        switch state {
        case .charging: "充电中"
        case .discharging: "使用中"
        case .idle: store.snapshot.speedPercent > 0 ? "运行中" : "待机"
        default: store.snapshot.speedPercent > 0 ? "运行中" : "待机"
        }
    }

    // MARK: - 2. Interactive Hardware Power-Flow Topology (Unified Watts + Animated Icons)

    private var powerFlowTelemetryCard: some View {
        let bat = store.snapshot.battery
        let port = store.snapshot.powerStatus
        let motor = store.snapshot.motor
        let batPct = store.snapshot.effectiveBatteryPercent?.percent ?? 50

        // Physically unified Watt (W) metrics across Port -> Battery -> Motor.
        // Guards against real-hardware firmware builds that send `0 mV / 0 mA` when unplugged,
        // or report VBUS voltage without an independent VBUS current shunt during charging (e.g. W96D).
        let motorW = motor?.powerW(fallbackBatteryMv: bat?.voltageMv)
        let estimatedInputW: Double? = {
            guard port?.chargeState == .charging else { return nil }
            let loadW = (bat?.powerW ?? 0) + (motorW ?? 0)
            guard loadW >= 0.05 else { return nil }
            return loadW / 0.90
        }()

        let portPowerLabel: String = {
            guard let port, port.isEffectivelyConnected else { return "未接入" }
            if let measuredW = port.measuredPowerW {
                return String(format: "%.2f W", measuredW)
            }
            if let estW = estimatedInputW {
                return String(format: "~%.2f W", estW)
            }
            if port.vbusMv >= 1000 {
                return String(format: "%.1f V", port.vbusV)
            }
            return "已接入"
        }()

        let isChargingFlow = port?.chargeState == .charging || (port?.measuredPowerW ?? 0) > 0.05
        let batteryPowerLabel: String = {
            guard let bat else { return "--" }
            if port?.chargeState == .charging, bat.powerW >= 0.01 {
                return String(format: "+%.2f W", bat.powerW)
            }
            return String(format: "%.2f W", bat.powerW)
        }()
        let motorPowerLabel: String = motorW.map { String(format: "%.2f W", $0) } ?? "--"

        return VStack(alignment: .leading, spacing: 12) {
            SectionLabelView("能量流与详细电参")

            PowerFlowTopologyView(
                selectedNode: $selectedNode,
                portSubtitle: portPowerLabel,
                batterySubtitle: batteryPowerLabel,
                motorSubtitle: motorPowerLabel,
                batteryPercent: batPct,
                fanSpeedPercent: store.snapshot.speedPercent,
                isChargingFlow: isChargingFlow,
                isMotorFlow: (motor?.currentMa ?? 0) > 15 || store.snapshot.speedPercent > 0
            )

            // Selected Hardware Node Deep Geek Telemetry Tray
            VStack(alignment: .leading, spacing: 4) {
                switch selectedNode {
                case .port:
                    KeyValueRowView(label: "通路状态", value: humanChargeState(port?.chargeState))
                    KeyValueRowView(label: "接入状态", value: port?.isEffectivelyConnected == true ? "已接电源" : "未接电源")
                    KeyValueRowView(label: "VBUS 电压", value: port.map { String(format: "%.3f V", $0.vbusV) } ?? "--")
                    if let measuredW = port?.measuredPowerW, let ma = port?.vbusMa {
                        KeyValueRowView(label: "VBUS 电流", value: "\(ma) mA")
                        KeyValueRowView(label: "接口输入", value: String(format: "%.2f W", measuredW))
                    } else if let estW = estimatedInputW {
                        KeyValueRowView(label: "估算输入", value: String(format: "~%.2f W", estW))
                    }

                case .battery:
                    KeyValueRowView(label: "电芯电压", value: bat.map { String(format: "%.3f V", $0.voltageV) } ?? "--")
                    KeyValueRowView(label: "电芯电流", value: bat.map { "\($0.absoluteCurrentMa) mA" } ?? "--")
                    KeyValueRowView(label: port?.chargeState == .charging ? "电芯充入" : "电芯输出", value: bat.map { String(format: "%.2f W", $0.powerW) } ?? "--")
                    KeyValueRowView(label: "剩余能量", value: formatWh(bat?.remainingMwh))
                    KeyValueRowView(label: "标称容量", value: formatWh(bat?.capacityMwh))
                    KeyValueRowView(label: "累计放电", value: formatWh(bat?.dischargedMwh))
                    if let baseMv = bat?.noLoadVoltageMv, baseMv > 0 {
                        KeyValueRowView(label: "空载基准", value: String(format: "%.3f V", Double(baseMv) / 1000.0))
                    }
                    if let uvloMv = bat?.undervoltageMv, uvloMv > 0 {
                        KeyValueRowView(label: "欠压保护", value: String(format: "%.3f V", Double(uvloMv) / 1000.0))
                    }
                    if let temp = bat?.temperatureC {
                        KeyValueRowView(label: "电芯温度", value: "\(temp) ℃")
                    }

                case .motor:
                    KeyValueRowView(label: "电机功耗", value: motorPowerLabel)
                    KeyValueRowView(label: "电机电压", value: motor?.voltageV.map { String(format: "%.3f V", $0) } ?? "--")
                    KeyValueRowView(label: "电机电流", value: motor.map { "\($0.currentMa) mA" } ?? "--")
                    KeyValueRowView(label: "运行风速", value: "\(store.snapshot.speedPercent)%")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(FanColor.recessedWellSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .id(selectedNode)
            .transition(.opacity.combined(with: .offset(y: 4)))
        }
        .fanCard(padding: 18, cornerRadius: 22)
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: selectedNode)
    }

    // MARK: - 3. Crystal-Clear Step-by-Step Battery Cell Calibrator

    private var calibratorCard: some View {
        let intMah = Int(capacityMah.rounded())
        let computedMwh = (try? FanValidation.calculateCapacityMwh(mah: intMah, nominalVoltageV: nominalVoltage))
            ?? Int((Double(intMah) * nominalVoltage).rounded())
        let voltLabel = formatNominalVoltage(nominalVoltage)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                FanHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    isCalibrationExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "tuningfork")
                        .font(.subheadline)
                        .foregroundStyle(FanColor.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(FanColor.elevatedSurface)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("电量统计与校准")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("容量设置与统计清零")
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
                VStack(alignment: .leading, spacing: 16) {
                    Divider().overlay(FanColor.borderSubtle).padding(.top, 14)

                    // Step 1: Clear Nominal Voltage Row
                    VStack(alignment: .leading, spacing: 8) {
                        Text("电芯电压")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FanColor.textSecondary)

                        HStack(spacing: 4) {
                            ForEach(nominalVoltages, id: \.self) { v in
                                let isSelected = nominalVoltage == v
                                Button {
                                    FanHaptics.selection()
                                    nominalVoltage = v
                                } label: {
                                    Text(formatNominalVoltage(v))
                                        .font(.caption.weight(isSelected ? .semibold : .medium).monospacedDigit())
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 34)
                                        .foregroundStyle(isSelected ? FanColor.textPrimary : FanColor.textSecondary)
                                        .background {
                                            if isSelected {
                                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                    .fill(FanColor.cardSurface)
                                                    .shadow(color: FanColor.cardShadow, radius: 3, y: 1)
                                                    .matchedGeometryEffect(id: "nomVolt", in: voltageNamespace)
                                            }
                                        }
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(FanColor.elevatedSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .animation(.spring(response: 0.26, dampingFraction: 0.84), value: nominalVoltage)
                    }

                    // Step 2: Clear Capacity (mAh) Row with ±100 Step Buttons + Tap-to-Type + Inertia Ruler
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("电芯容量")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FanColor.textSecondary)
                            Spacer()
                            HStack(spacing: 8) {
                                Button {
                                    FanHaptics.selection()
                                    capacityMah = max(1000, capacityMah - 100)
                                } label: {
                                    Image(systemName: "minus")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(FanColor.textPrimary)
                                        .frame(width: 26, height: 26)
                                        .background(FanColor.elevatedSurface)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(TactileScaleButtonStyle())

                                Button {
                                    manualMahInput = "\(intMah)"
                                    isManualMahAlertPresented = true
                                } label: {
                                    Text("\(intMah) mAh")
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(FanColor.textPrimary)
                                        .frame(minWidth: 74)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    FanHaptics.selection()
                                    capacityMah = min(10000, capacityMah + 100)
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(FanColor.textPrimary)
                                        .frame(width: 26, height: 26)
                                        .background(FanColor.elevatedSurface)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(TactileScaleButtonStyle())
                            }
                        }

                        TactileScaleRulerView(
                            value: $capacityMah,
                            range: 1000...10000,
                            step: 100,
                            majorInterval: 10,
                            tickSpacing: 11,
                            labelFormatter: { mah in "\(Int(mah.rounded()))" },
                            onCommit: { _ in }
                        )
                    }

                    // Step 3: Transparent Formula Preview Box (Tap to Enter Exact mWh)
                    Button {
                        manualMwhInput = "\(computedMwh)"
                        isManualMwhAlertPresented = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("换算能量")
                                    .font(.caption2)
                                    .foregroundStyle(FanColor.textTertiary)
                                Text("\(voltLabel) × \(intMah) mAh")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(FanColor.textSecondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(String(format: "%.2f Wh", Double(computedMwh) / 1000.0))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(FanColor.textPrimary)
                                Text("\(computedMwh) mWh")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(FanColor.textTertiary)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(FanColor.elevatedSurface.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(TactileScaleButtonStyle(scale: 0.985))

                    // Step 4: Actions
                    HStack(spacing: 10) {
                        HoldToConfirmCapsuleButton(
                            title: "长按清零",
                            holdingTitle: "清零中…",
                            holdDuration: 0.8
                        ) {
                            Task { await store.clearBatteryStats() }
                        }

                        Button("写入设备") {
                            Task { await store.setBatteryCapacityMwh(computedMwh) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FanColor.onInkPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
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

    private func formatNominalVoltage(_ v: Double) -> String {
        let hundredths = Int((v * 100).rounded())
        if hundredths % 10 == 0 {
            return String(format: "%.1f V", v)
        }
        return String(format: "%.2f V", v)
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
