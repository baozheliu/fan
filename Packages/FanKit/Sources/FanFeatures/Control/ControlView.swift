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
    @State private var scrubbedGear: Int?

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    if store.connectionState.isConnected {
                        heroWindStage
                        scrubbableGearStrip
                        quickModeGrid
                        if !store.selectedMetrics.isEmpty {
                            compactMetricsStrip
                        }
                    } else if case .connecting(let deviceName, let stage) = store.connectionState {
                        connectingView(deviceName: deviceName, stage: stage)
                    } else {
                        disconnectedHeroView
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }
            .contentMargins(.bottom, 28, for: .scrollContent)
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

    // MARK: - Hero Wind Stage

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
            .padding(.top, 2)

            if store.snapshot.speedPercent == 0 && store.snapshot.shutdownDelaySeconds > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                    Text("停转 \(ExpandableDurationControl.formatHumanDuration(store.snapshot.shutdownDelaySeconds)) 后自动休眠")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                    Spacer()
                    Button("保持常连") {
                        FanHaptics.selection()
                        Task { await store.setShutdownDelay(0) }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FanColor.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(FanColor.elevatedSurface)
                    .clipShape(Capsule())
                    .buttonStyle(TactileScaleButtonStyle())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(FanColor.cardSurface)
                .clipShape(Capsule())
                .overlay(
                    Capsule().strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
                )
                .shadow(color: FanColor.cardShadow, radius: 8, y: 3)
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
            return "极速风"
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
        if store.snapshot.isTurboOn {
            return "轻点暂停 · 满载运行中"
        }
        return "轻点暂停 · 滑动调速"
    }

    // MARK: - Horizontally Scrubbable & Tappable Tactile Gear Strip

    private var scrubbableGearStrip: some View {
        let activeGear: Int? = {
            if let scrubbedGear { return scrubbedGear }
            if store.snapshot.isTurboOn || store.snapshot.isNaturalWindOn { return nil }
            return store.snapshot.gear
        }()

        return GeometryReader { geo in
            let innerWidth = max(1, geo.size.width - 10)
            HStack(spacing: 4) {
                ForEach(0...4, id: \.self) { gear in
                    let isSelected = activeGear == gear

                    Button {
                        Task { await store.setGear(gear) }
                    } label: {
                        VStack(spacing: 1) {
                            Text(gear == 0 ? "关" : "\(gear)")
                                .font(.system(size: 15, weight: isSelected ? .semibold : .medium, design: .rounded))
                            if gear > 0 && gear <= store.snapshot.speedCalibration.count {
                                Text("\(store.snapshot.speedCalibration[gear - 1])%")
                                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                                    .opacity(isSelected ? 0.72 : 0.42)
                            }
                        }
                        .foregroundStyle(isSelected ? FanColor.onInkPrimary : FanColor.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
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
            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
            )
            .shadow(color: FanColor.cardShadow, radius: 12, y: 5)
            .gesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { value in
                        let clampedX = min(max(value.location.x - 5, 0), innerWidth - 0.1)
                        let idx = min(4, max(0, Int((clampedX / innerWidth) * 5.0)))
                        if scrubbedGear != idx {
                            scrubbedGear = idx
                            FanHaptics.selection()
                        }
                    }
                    .onEnded { _ in
                        if let target = scrubbedGear {
                            scrubbedGear = nil
                            Task { await store.setGear(target) }
                        }
                    }
            )
        }
        .frame(height: 58)
        .animation(.spring(response: 0.26, dampingFraction: 0.82), value: activeGear)
    }

    // MARK: - Quick Mode 2x2 Pure Monochrome Grid (No Dark Red / No Colored Outlines)

    private var quickModeGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            if store.snapshot.capabilities.supportsNaturalWind {
                modeTile(
                    icon: "wind",
                    title: "自然风",
                    detail: store.snapshot.isNaturalWindOn ? "柔和起伏中" : "已关闭",
                    isActive: store.snapshot.isNaturalWindOn
                ) {
                    Task { await store.setNaturalWind(!store.snapshot.isNaturalWindOn) }
                }
            }

            if store.snapshot.capabilities.supportsTurbo {
                modeTile(
                    icon: "bolt.fill",
                    title: "极速风",
                    detail: turboTileDetail,
                    isActive: store.snapshot.isTurboOn,
                    trailingPillText: store.snapshot.capabilities.turboTimeMaxSeconds > 0 ? "\(store.snapshot.turboDurationSeconds)s" : nil,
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
                    isActive: timerActive
                ) {
                    FanHaptics.selection()
                    isTimerSheetPresented = true
                }
            }

            if store.snapshot.capabilities.supportsLight {
                let isNightDimmed = !store.snapshot.isLightOn
                let active = store.snapshot.capabilities.supportsNightMode ? isNightDimmed : store.snapshot.isLightOn
                modeTile(
                    icon: isNightDimmed ? "moon.fill" : "sun.max",
                    title: store.snapshot.capabilities.supportsNightMode ? "夜间熄灯" : "机身灯光",
                    detail: store.snapshot.capabilities.supportsNightMode
                        ? (isNightDimmed ? "已熄灯" : "正常亮起")
                        : (store.snapshot.isLightOn ? "已开启" : "已关闭"),
                    isActive: active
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
        return "短时满载送风"
    }

    private func modeTile(
        icon: String,
        title: String,
        detail: String,
        isActive: Bool,
        trailingPillText: String? = nil,
        onTrailingTap: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        ZStack(alignment: .topTrailing) {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(isActive ? FanColor.onInkPrimary : FanColor.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(isActive ? FanColor.onInkPrimary.opacity(0.14) : FanColor.elevatedSurface)
                            .clipShape(Circle())

                        Spacer()

                        if isActive && trailingPillText == nil {
                            Circle()
                                .fill(FanColor.onInkPrimary.opacity(0.85))
                                .frame(width: 5, height: 5)
                                .padding(.trailing, 2)
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isActive ? FanColor.onInkPrimary : FanColor.textPrimary)
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(isActive ? FanColor.onInkPrimary.opacity(0.72) : FanColor.textSecondary)
                            .lineLimit(1)
                            .monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(15)
                .background(isActive ? FanColor.inkPrimary : FanColor.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(isActive ? Color.clear : FanColor.borderSubtle, lineWidth: 0.6)
                )
                .shadow(color: FanColor.cardShadow, radius: isActive ? 14 : 10, y: isActive ? 6 : 4)
            }
            .buttonStyle(TactileScaleButtonStyle())
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isActive)
            .accessibilityLabel("\(title)，\(detail)")

            if let trailingPillText, let onTrailingTap {
                Button(action: onTrailingTap) {
                    Text(trailingPillText)
                        .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(isActive ? FanColor.onInkPrimary.opacity(0.82) : FanColor.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isActive ? FanColor.onInkPrimary.opacity(0.14) : FanColor.elevatedSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(TactileScaleButtonStyle())
                .padding(12)
                .accessibilityLabel("设置\(title)时长，当前 \(trailingPillText)")
            }
        }
    }

    // MARK: - Compact Single-Row Live Metrics Bar (Fits cleanly in one viewport!)

    private var compactMetricsStrip: some View {
        Button {
            FanHaptics.selection()
            isMetricPickerPresented = true
        } label: {
            HStack(spacing: 0) {
                ForEach(Array(store.selectedMetrics.enumerated()), id: \.element.id) { index, metric in
                    let pair = store.snapshot.formattedMetric(metric)
                    if index > 0 {
                        Rectangle()
                            .fill(FanColor.borderSubtle)
                            .frame(width: 0.75, height: 24)
                    }
                    VStack(spacing: 3) {
                        Text(pair.value)
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(FanColor.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(pair.title)
                            .font(.system(size: 10))
                            .foregroundStyle(FanColor.textTertiary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 4)
                }
            }
            .padding(.vertical, 13)
            .padding(.horizontal, 10)
            .background(FanColor.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
            )
            .shadow(color: FanColor.cardShadow, radius: 10, y: 4)
        }
        .buttonStyle(TactileScaleButtonStyle(scale: 0.985))
        .accessibilityLabel("实时状态，轻点自定义显示项目")
    }

    // MARK: - Disconnected & Connecting Minimal States

    private var disconnectedHeroView: some View {
        VStack(spacing: 28) {
            Spacer().frame(height: 36)

            ZStack {
                Circle()
                    .fill(FanColor.cardSurface)
                    .frame(width: 142, height: 142)
                    .shadow(color: FanColor.cardShadow, radius: 22, y: 10)
                    .overlay(
                        Circle().strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
                    )

                Circle()
                    .strokeBorder(FanColor.elevatedSurface, lineWidth: 1.5)
                    .frame(width: 112, height: 112)

                Image(systemName: "fan")
                    .font(.system(size: 42, weight: .ultraLight))
                    .foregroundStyle(FanColor.textPrimary)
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
                                Capsule().strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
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
        let displayName = FanColor.cleanDeviceName(deviceName, isSimulated: deviceName.contains("虚拟"))
        return VStack(spacing: 24) {
            Spacer().frame(height: 56)

            ZStack {
                Circle()
                    .fill(FanColor.cardSurface)
                    .frame(width: 128, height: 128)
                    .shadow(color: FanColor.cardShadow, radius: 18, y: 8)
                Circle()
                    .stroke(FanColor.borderSubtle, lineWidth: 1.5)
                    .frame(width: 146, height: 146)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(FanColor.inkPrimary)
                    .symbolEffect(.variableColor.iterative)
            }

            VStack(spacing: 6) {
                Text("正在连接 \(displayName)")
                    .font(.headline)
                    .foregroundStyle(FanColor.textPrimary)
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(FanColor.inkPrimary)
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
            .overlay(Capsule().strokeBorder(FanColor.borderSubtle, lineWidth: 0.6))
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
                                        .strokeBorder(FanColor.borderSubtle, lineWidth: isSelected ? 0 : 0.6)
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
                    .tint(FanColor.inkPrimary)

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
                        .foregroundStyle(FanColor.textPrimary)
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
                                .background(isSelected ? FanColor.inkPrimary : FanColor.cardSurface)
                                .foregroundStyle(isSelected ? FanColor.onInkPrimary : FanColor.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(FanColor.borderSubtle, lineWidth: isSelected ? 0 : 0.6)
                                )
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
                .tint(FanColor.inkPrimary)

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
                                            .foregroundStyle(FanColor.inkPrimary)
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
