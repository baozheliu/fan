import FanDesignSystem
import FanDomain
import SwiftUI

public struct ControlView: View {
    @Bindable var store: FanAppStore
    @Namespace private var gearNamespace

    @State private var isMetricPickerPresented = false
    @State private var isTimerSheetPresented = false
    @State private var isTurboSheetPresented = false
    @State private var lastNonZeroSpeed: Int = 35

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    if store.connectionState.isConnected {
                        heroWindStage
                        gearStrip
                        quickModeGrid
                        if !store.selectedMetrics.isEmpty {
                            liveMetricsCard
                        }
                    } else if case .connecting(let deviceName, let stage) = store.connectionState {
                        connectingView(deviceName: deviceName, stage: stage)
                    } else {
                        disconnectedHeroView
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .background(FanColor.canvasBackground.ignoresSafeArea())
            .navigationTitle(store.connectionState.isConnected ? "风力" : "风扇")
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
            .sheet(isPresented: $isMetricPickerPresented) {
                MetricPickerSheet(store: store)
            }
            .sheet(isPresented: $isTimerSheetPresented) {
                TimerPickerSheet(store: store)
            }
            .sheet(isPresented: $isTurboSheetPresented) {
                TurboDurationSheet(store: store)
            }
            .onChange(of: store.snapshot.speedPercent) { _, newValue in
                if newValue > 0 {
                    lastNonZeroSpeed = newValue
                }
            }
            .onAppear {
                if store.snapshot.speedPercent > 0 {
                    lastNonZeroSpeed = store.snapshot.speedPercent
                }
            }
        }
    }

    // MARK: - Hero Wind Stage (Floats directly on the ceramic canvas)

    private var heroWindStage: some View {
        VStack(spacing: 14) {
            TactileWindDialView(
                speedPercent: store.snapshot.speedPercent,
                modeTitle: heroModeTitle,
                subtitle: heroSubtitle,
                isRunning: isFanRunning,
                isNaturalWind: store.snapshot.isNaturalWindOn,
                isTurbo: store.snapshot.isTurboOn,
                gearDetents: store.snapshot.speedCalibration,
                onDragSpeed: { pct in
                    Task { await store.setSpeed(pct, commitImmediately: false) }
                },
                onCommitSpeed: { pct in
                    Task { await store.setSpeed(pct, commitImmediately: true) }
                },
                onTapCenterToggle: {
                    if isFanRunning {
                        Task { await store.setGear(0) }
                    } else {
                        let resumeTarget = max(15, lastNonZeroSpeed)
                        Task { await store.setSpeed(resumeTarget, commitImmediately: true) }
                    }
                }
            )
            .padding(.top, 4)

            if store.snapshot.speedPercent == 0 && store.snapshot.shutdownDelaySeconds > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz")
                        .font(.caption)
                        .foregroundStyle(FanColor.warningAmber)
                    Text("停转 \(ExpandableDurationControl.formatHumanDuration(store.snapshot.shutdownDelaySeconds)) 后自动休眠")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                    Spacer()
                    Button("保持常连") {
                        FanHaptics.selection()
                        Task { await store.setShutdownDelay(0) }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FanColor.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(FanColor.accentSoft)
                    .clipShape(Capsule())
                    .buttonStyle(TactileScaleButtonStyle())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(FanColor.cardSurface)
                .clipShape(Capsule())
                .overlay(
                    Capsule().strokeBorder(FanColor.warningAmber.opacity(0.25), lineWidth: 0.75)
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: store.snapshot.speedPercent == 0)
    }

    private var isFanRunning: Bool {
        store.snapshot.speedPercent > 0 || store.snapshot.isTurboOn || store.snapshot.isNaturalWindOn
    }

    private var heroModeTitle: String {
        if store.snapshot.isTurboOn {
            if store.snapshot.turboRemainingSeconds > 0 {
                return "极速 · 剩 \(store.snapshot.turboRemainingSeconds) 秒"
            }
            return "极速模式"
        }
        if store.snapshot.isNaturalWindOn {
            return "自然风"
        }
        if store.snapshot.speedPercent == 0 {
            return "已暂停"
        }
        return store.snapshot.speedFeelLabel
    }

    private var heroSubtitle: String {
        if store.snapshot.isNaturalWindOn {
            return "风速随曲线柔和起伏"
        }
        if store.snapshot.isTurboOn {
            return "满载送风中"
        }
        return "滑动表盘调速"
    }

    // MARK: - Tactile Sliding Gear Strip

    private var gearStrip: some View {
        HStack(spacing: 4) {
            ForEach(0...4, id: \.self) { gear in
                let isSelected = !store.snapshot.isTurboOn
                    && !store.snapshot.isNaturalWindOn
                    && store.snapshot.gear == gear

                Button {
                    Task { await store.setGear(gear) }
                } label: {
                    VStack(spacing: 1) {
                        Text(gear == 0 ? "关" : "\(gear)")
                            .font(.system(size: 16, weight: isSelected ? .semibold : .medium, design: .rounded))
                        if gear > 0 && gear <= store.snapshot.speedCalibration.count {
                            Text("\(store.snapshot.speedCalibration[gear - 1])%")
                                .font(.system(size: 10, weight: .medium).monospacedDigit())
                                .opacity(isSelected ? 0.78 : 0.45)
                        }
                    }
                    .foregroundStyle(isSelected ? FanColor.onInkPrimary : FanColor.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(FanColor.inkPrimary)
                                .matchedGeometryEffect(id: "activeGear", in: gearNamespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(gear == 0 ? "关闭风扇" : "\(gear) 挡")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(5)
        .background(FanColor.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(FanColor.borderSubtle, lineWidth: 0.75)
        )
        .shadow(color: FanColor.cardShadow, radius: 12, y: 5)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: store.snapshot.gear)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: store.snapshot.isNaturalWindOn)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: store.snapshot.isTurboOn)
    }

    // MARK: - Quick Mode 2x2 Tactile Grid

    private var quickModeGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            if store.snapshot.capabilities.supportsNaturalWind {
                modeTile(
                    icon: "wind",
                    title: "自然风",
                    detail: store.snapshot.isNaturalWindOn ? "柔和起伏中" : "已关闭",
                    isActive: store.snapshot.isNaturalWindOn,
                    activeColor: FanColor.curveGreen
                ) {
                    Task { await store.setNaturalWind(!store.snapshot.isNaturalWindOn) }
                }
            }

            if store.snapshot.capabilities.supportsTurbo {
                modeTile(
                    icon: "flame.fill",
                    title: "极速风",
                    detail: turboTileDetail,
                    isActive: store.snapshot.isTurboOn,
                    activeColor: FanColor.dangerRed,
                    trailingIcon: store.snapshot.capabilities.turboTimeMaxSeconds > 0 ? "slider.horizontal.3" : nil,
                    onTrailingTap: store.snapshot.capabilities.turboTimeMaxSeconds > 0 ? {
                        FanHaptics.selection()
                        isTurboSheetPresented = true
                    } : nil
                ) {
                    Task { await store.setTurbo(!store.snapshot.isTurboOn) }
                }
            }

            if store.snapshot.capabilities.supportsTimer {
                let timerActive = store.snapshot.timerRemainingSeconds > 0
                modeTile(
                    icon: "timer",
                    title: "定时关机",
                    detail: timerActive
                        ? "剩 \(ExpandableDurationControl.formatHumanDuration(store.snapshot.timerRemainingSeconds))"
                        : "未开启",
                    isActive: timerActive,
                    activeColor: FanColor.accent
                ) {
                    FanHaptics.selection()
                    isTimerSheetPresented = true
                }
            }

            if store.snapshot.capabilities.supportsLight {
                let isNightDimmed = !store.snapshot.isLightOn
                modeTile(
                    icon: isNightDimmed ? "moon.fill" : "sun.max",
                    title: store.snapshot.capabilities.supportsNightMode ? "夜间熄灯" : "机身灯光",
                    detail: store.snapshot.capabilities.supportsNightMode
                        ? (isNightDimmed ? "已熄灯" : "正常亮起")
                        : (store.snapshot.isLightOn ? "已开启" : "已关闭"),
                    isActive: store.snapshot.capabilities.supportsNightMode ? isNightDimmed : store.snapshot.isLightOn,
                    activeColor: FanColor.warningAmber
                ) {
                    Task { await store.setLight(!store.snapshot.isLightOn) }
                }
            }
        }
    }

    private var turboTileDetail: String {
        if store.snapshot.isTurboOn {
            if store.snapshot.turboRemainingSeconds > 0 {
                return "剩 \(store.snapshot.turboRemainingSeconds) 秒"
            }
            return "满载运行中"
        }
        return "单次 \(store.snapshot.turboDurationSeconds) 秒"
    }

    private func modeTile(
        icon: String,
        title: String,
        detail: String,
        isActive: Bool,
        activeColor: Color,
        trailingIcon: String? = nil,
        onTrailingTap: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        ZStack(alignment: .topTrailing) {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Image(systemName: icon)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(isActive ? activeColor : FanColor.textSecondary)
                            .frame(width: 36, height: 36)
                            .background(isActive ? activeColor.opacity(0.14) : FanColor.elevatedSurface)
                            .clipShape(Circle())
                        Spacer()
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FanColor.textPrimary)
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(isActive ? activeColor : FanColor.textSecondary)
                            .lineLimit(1)
                            .monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(FanColor.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(isActive ? activeColor.opacity(0.45) : FanColor.borderSubtle, lineWidth: isActive ? 1.2 : 0.75)
                )
                .shadow(color: FanColor.cardShadow, radius: 10, y: 4)
            }
            .buttonStyle(TactileScaleButtonStyle())
            .accessibilityLabel("\(title)，\(detail)")

            if let trailingIcon, let onTrailingTap {
                Button(action: onTrailingTap) {
                    Image(systemName: trailingIcon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FanColor.textTertiary)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(6)
                .accessibilityLabel("设置\(title)时长")
            }
        }
    }

    // MARK: - Glanceable Live Metrics Strip

    private var liveMetricsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("实时状态")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(FanColor.textSecondary)
                Spacer()
                Button("自定义") {
                    FanHaptics.selection()
                    isMetricPickerPresented = true
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(FanColor.accent)
                .buttonStyle(.plain)
            }

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                spacing: 12
            ) {
                ForEach(store.selectedMetrics) { metric in
                    let pair = store.snapshot.formattedMetric(metric)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pair.title)
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                            .lineLimit(1)
                        Text(pair.value)
                            .font(.system(size: 18, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(FanColor.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(FanColor.elevatedSurface.opacity(0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    // MARK: - Disconnected & Connecting Minimal States

    private var disconnectedHeroView: some View {
        VStack(spacing: 28) {
            Spacer().frame(height: 36)

            ZStack {
                Circle()
                    .fill(FanColor.cardSurface)
                    .frame(width: 140, height: 140)
                    .shadow(color: FanColor.cardShadow, radius: 20, y: 10)
                    .overlay(
                        Circle().strokeBorder(FanColor.borderSubtle, lineWidth: 0.75)
                    )

                Circle()
                    .strokeBorder(FanColor.elevatedSurface, lineWidth: 1.5)
                    .frame(width: 112, height: 112)

                Image(systemName: "fan")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(FanColor.textSecondary)
            }

            VStack(spacing: 8) {
                Text("连接你的风扇")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(FanColor.textPrimary)

                Text("打开风扇并靠近手机，即可调节风速与自然风")
                    .font(.subheadline)
                    .foregroundStyle(FanColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }

            VStack(spacing: 12) {
                Button {
                    FanHaptics.impact(.light)
                    store.isScannerPresented = true
                } label: {
                    Text("搜索附近风扇")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FanColor.onInkPrimary)
                        .frame(maxWidth: 240)
                        .frame(height: 50)
                        .background(FanColor.inkPrimary)
                        .clipShape(Capsule())
                }
                .buttonStyle(TactileScaleButtonStyle())

                if let lastName = store.lastConnectedDeviceName, store.lastConnectedDeviceId != nil {
                    Button {
                        FanHaptics.impact(.light)
                        Task { await store.reconnectLastDevice() }
                    } label: {
                        Text("重连 \(lastName)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                            .frame(maxWidth: 240)
                            .frame(height: 46)
                            .background(FanColor.cardSurface)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().strokeBorder(FanColor.borderSubtle, lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(TactileScaleButtonStyle())
                }

                Button {
                    FanHaptics.selection()
                    Task { await store.switchToSimulatedModeAndConnect() }
                } label: {
                    Text("先体验演示模式")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(FanColor.textSecondary)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }

            Spacer().frame(height: 40)
        }
        .frame(maxWidth: .infinity)
    }

    private func connectingView(deviceName: String, stage: String) -> some View {
        VStack(spacing: 24) {
            Spacer().frame(height: 56)

            ZStack {
                Circle()
                    .fill(FanColor.cardSurface)
                    .frame(width: 128, height: 128)
                    .shadow(color: FanColor.cardShadow, radius: 18, y: 8)
                Circle()
                    .stroke(FanColor.accent.opacity(0.28), lineWidth: 1.5)
                    .frame(width: 146, height: 146)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(FanColor.accent)
                    .symbolEffect(.variableColor.iterative)
            }

            VStack(spacing: 6) {
                Text("正在连接 \(deviceName)")
                    .font(.headline)
                    .foregroundStyle(FanColor.textPrimary)
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(FanColor.accent)
                    Text(stage)
                        .font(.subheadline)
                        .foregroundStyle(FanColor.textSecondary)
                }
            }

            Button("取消") {
                FanHaptics.impact(.light)
                store.cancelConnecting()
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(FanColor.textSecondary)
            .padding(.horizontal, 28)
            .padding(.vertical, 10)
            .background(FanColor.cardSurface)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(FanColor.borderSubtle, lineWidth: 0.75))
            .buttonStyle(TactileScaleButtonStyle())

            Spacer().frame(height: 60)
        }
        .frame(maxWidth: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }
}

// MARK: - Dedicated Timer Bottom Sheet

private struct TimerPickerSheet: View {
    @Bindable var store: FanAppStore
    @Environment(\.dismiss) private var dismiss
    @State private var minutes: Double = 0

    private let quickPresets: [(label: String, seconds: Int)] = [
        ("关闭", 0),
        ("15 分钟", 900),
        ("30 分钟", 1800),
        ("1 小时", 3600),
        ("1.5 小时", 5400),
        ("2 小时", 7200),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                VStack(spacing: 4) {
                    Text(minutes == 0 ? "不定时" : ExpandableDurationControl.formatHumanDuration(Int(minutes) * 60))
                        .font(.system(size: 32, weight: .light, design: .rounded).monospacedDigit())
                        .foregroundStyle(minutes > 0 ? FanColor.textPrimary : FanColor.textTertiary)
                    Text(minutes > 0 ? "到点后风扇将自动停止" : "选择以下时长或滑动微调")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                }
                .padding(.top, 8)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(quickPresets, id: \.seconds) { item in
                        let isSelected = Int(minutes) * 60 == item.seconds
                        Button {
                            FanHaptics.selection()
                            minutes = Double(item.seconds / 60)
                            Task { await store.setTimerSeconds(item.seconds) }
                        } label: {
                            Text(item.label)
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(isSelected ? FanColor.inkPrimary : FanColor.cardSurface)
                                .foregroundStyle(isSelected ? FanColor.onInkPrimary : FanColor.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(FanColor.borderSubtle, lineWidth: isSelected ? 0 : 0.75)
                                )
                        }
                        .buttonStyle(TactileScaleButtonStyle())
                    }
                }

                VStack(spacing: 8) {
                    Slider(value: $minutes, in: 0...120, step: 5) { editing in
                        if !editing {
                            FanHaptics.selection()
                            Task { await store.setTimerSeconds(Int(minutes) * 60) }
                        }
                    }
                    .tint(FanColor.accent)

                    HStack {
                        Text("0 分")
                        Spacer()
                        Text("2 小时")
                    }
                    .font(.caption2)
                    .foregroundStyle(FanColor.textTertiary)
                }
                .padding(.horizontal, 4)

                Spacer()
            }
            .padding(20)
            .background(FanColor.canvasBackground.ignoresSafeArea())
            .navigationTitle("定时关机")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                minutes = Double((store.snapshot.timerRemainingSeconds + 30) / 60)
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Dedicated Turbo Duration Sheet

private struct TurboDurationSheet: View {
    @Bindable var store: FanAppStore
    @Environment(\.dismiss) private var dismiss
    @State private var seconds: Double = 199

    var body: some View {
        let maxSec = max(60, store.snapshot.capabilities.turboTimeMaxSeconds)
        let presets = [10, 60, 180, 300, 600].filter { $0 <= maxSec }

        NavigationStack {
            VStack(spacing: 24) {
                VStack(spacing: 4) {
                    Text("\(Int(seconds.rounded())) 秒")
                        .font(.system(size: 32, weight: .light, design: .rounded).monospacedDigit())
                        .foregroundStyle(FanColor.dangerRed)
                    Text("单次开启极速风后的持续时间")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                }
                .padding(.top, 8)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 10)], spacing: 10) {
                    ForEach(presets, id: \.self) { sec in
                        let isSelected = Int(seconds.rounded()) == sec
                        Button {
                            FanHaptics.selection()
                            seconds = Double(sec)
                            Task { await store.setTurboDuration(sec) }
                        } label: {
                            Text("\(sec) 秒")
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(isSelected ? FanColor.dangerRed : FanColor.cardSurface)
                                .foregroundStyle(isSelected ? .white : FanColor.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(TactileScaleButtonStyle())
                    }
                }

                Slider(value: $seconds, in: 10...Double(maxSec), step: 10) { editing in
                    if !editing {
                        FanHaptics.selection()
                        Task { await store.setTurboDuration(Int(seconds.rounded())) }
                    }
                }
                .tint(FanColor.dangerRed)

                Spacer()
            }
            .padding(20)
            .background(FanColor.canvasBackground.ignoresSafeArea())
            .navigationTitle("极速风时长")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                seconds = Double(store.snapshot.turboDurationSeconds)
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Live Metric Picker Sheet

private struct MetricPickerSheet: View {
    @Bindable var store: FanAppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(DashboardMetricCategory.allCases) { category in
                    Section(category.rawValue) {
                        ForEach(DashboardMetricKind.allCases.filter { $0.category == category }) { kind in
                            let isSelected = store.selectedMetrics.contains(kind)
                            Button {
                                store.toggleDashboardMetric(kind)
                            } label: {
                                HStack {
                                    Text(kind.title)
                                        .foregroundStyle(FanColor.textPrimary)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(FanColor.accent)
                                    }
                                }
                            }
                            .listRowBackground(FanColor.cardSurface)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FanColor.canvasBackground)
            .navigationTitle("显示数据（\(store.selectedMetrics.count)/4）")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
