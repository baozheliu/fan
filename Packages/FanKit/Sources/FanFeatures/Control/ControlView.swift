import FanDesignSystem
import FanDomain
import SwiftUI

public struct ControlView: View {
    @Bindable var store: FanAppStore
    @Namespace private var gearNamespace

    @State private var isTileEditorPresented = false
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
                        enduranceStatusPill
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
                if store.connectionState.isConnected {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            FanHaptics.selection()
                            isTileEditorPresented = true
                        } label: {
                            Image(systemName: "square.grid.2x2")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(FanColor.textPrimary)
                        }
                        .accessibilityLabel("自定义首页卡片")
                    }
                }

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
            .sheet(isPresented: $isTileEditorPresented) {
                ControlTilesEditorSheet(store: store)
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
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--open-timer") {
                    Task {
                        try? await Task.sleep(for: .milliseconds(900))
                        isTimerSheetPresented = true
                    }
                } else if ProcessInfo.processInfo.arguments.contains("--open-tile-editor") {
                    Task {
                        try? await Task.sleep(for: .milliseconds(900))
                        isTileEditorPresented = true
                    }
                }
                #endif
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
                    Text("停转 \(ExpandableDurationControl.formatHumanDuration(store.snapshot.shutdownDelaySeconds)) 后断蓝牙")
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
        "松手确认"
    }

    // MARK: - Horizontally Scrubbable & Tappable Tactile Gear Strip

    private var scrubbableGearStrip: some View {
        let activeGear: Int? = scrubbedGear ?? store.snapshot.matchedActiveGear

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

    // MARK: - Customizable Quick Mode Grid (User-Ordered, Addable & Removable)

    @ViewBuilder
    private var quickModeGrid: some View {
        let tiles = store.visibleControlTiles
        if tiles.isEmpty {
            Button {
                FanHaptics.selection()
                isTileEditorPresented = true
            } label: {
                Label("添加快捷卡片", systemImage: "plus")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(FanColor.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(FanColor.cardSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
                    )
            }
            .buttonStyle(TactileScaleButtonStyle())
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(tiles) { tile in
                    tileView(for: tile)
                        .contextMenu {
                            Button {
                                isTileEditorPresented = true
                            } label: {
                                Label("编辑与排序卡片", systemImage: "square.grid.2x2")
                            }
                            Button(role: .destructive) {
                                store.removeControlTile(tile)
                            } label: {
                                Label("从首页移除", systemImage: "minus.circle")
                            }
                        }
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.84), value: tiles)
        }
    }

    @ViewBuilder
    private func tileView(for tile: ControlTileKind) -> some View {
        switch tile {
        case .naturalWind:
            modeTile(
                icon: "wind",
                title: "自然风",
                detail: store.snapshot.isNaturalWindOn ? "运行中" : "已关闭",
                isActive: store.snapshot.isNaturalWindOn,
                iconMotion: .breeze
            ) {
                Task { await store.setNaturalWind(!store.snapshot.isNaturalWindOn) }
            }

        case .turbo:
            modeTile(
                icon: "bolt.fill",
                title: "极速风",
                detail: turboTileDetail,
                isActive: store.snapshot.isTurboOn,
                iconMotion: .thrust,
                trailingPillText: store.snapshot.capabilities.turboTimeMaxSeconds > 0 ? "\(store.snapshot.turboDurationSeconds)s" : nil,
                onTrailingTap: store.snapshot.capabilities.turboTimeMaxSeconds > 0 ? {
                    FanHaptics.selection()
                    isTurboSheetPresented = true
                } : nil
            ) {
                Task { await store.setTurbo(!store.snapshot.isTurboOn) }
            }

        case .timer:
            let timerSec = store.snapshot.timerRemainingSeconds
            let timerActive = timerSec > 0
            modeTile(
                icon: "timer",
                title: "定时关机",
                detail: timerActive
                    ? "剩 \(ExpandableDurationControl.formatHumanDuration(timerSec))"
                    : "未开启",
                isActive: timerActive,
                iconMotion: .detent,
                bottomProgress: timerActive ? min(1.0, max(0.05, Double(timerSec) / 7200.0)) : nil
            ) {
                FanHaptics.selection()
                isTimerSheetPresented = true
            }

        case .light:
            let isNightDimmed = !store.snapshot.isLightOn
            let active = store.snapshot.capabilities.supportsNightMode ? isNightDimmed : store.snapshot.isLightOn
            modeTile(
                icon: isNightDimmed ? "moon.fill" : "sun.max",
                title: store.snapshot.capabilities.supportsNightMode ? "夜间熄灯" : "机身灯光",
                detail: store.snapshot.capabilities.supportsNightMode
                    ? (isNightDimmed ? "已熄灯" : "正常亮起")
                    : (store.snapshot.isLightOn ? "已开启" : "已关闭"),
                isActive: active,
                iconMotion: .celestial
            ) {
                Task { await store.setLight(!store.snapshot.isLightOn) }
            }

        case .ecoMode:
            modeTile(
                icon: "leaf",
                title: "节能续航",
                detail: store.snapshot.isEcoModeOn ? "已开启" : "已关闭",
                isActive: store.snapshot.isEcoModeOn,
                iconMotion: .organic
            ) {
                Task { await store.setEcoMode(!store.snapshot.isEcoModeOn) }
            }

        case .alwaysOnBluetooth:
            let alwaysOn = store.isAlwaysOnBluetoothEnabled
            modeTile(
                icon: alwaysOn ? "dot.radiowaves.left.and.right" : "moon.zzz",
                title: "蓝牙常连",
                detail: alwaysOn ? "永不断开" : "\(ExpandableDurationControl.formatHumanDuration(store.snapshot.shutdownDelaySeconds))休眠",
                isActive: alwaysOn,
                iconMotion: .signal
            ) {
                Task { await store.setShutdownDelay(alwaysOn ? 300 : 0) }
            }

        case .gearDownMode:
            let isDirectOff = store.snapshot.gearDownMode == .directOff
            modeTile(
                icon: isDirectOff ? "power" : "chart.bar.fill",
                title: "机身「-」键",
                detail: isDirectOff ? "直接关机" : "逐级减挡",
                isActive: isDirectOff,
                iconMotion: .mechanical
            ) {
                Task { await store.setGearDownMode(isDirectOff ? .stepDown : .directOff) }
            }

        case .batteryOverview:
            let pct = store.snapshot.effectiveBatteryPercent.map { "\(Int($0.percent.rounded()))%" } ?? "--"
            let isCharging = store.snapshot.powerStatus?.chargeState == .charging
            modeTile(
                icon: isCharging ? "bolt.fill" : "battery.75percent",
                title: "电池续航",
                detail: isCharging ? "\(pct) · 充电中" : pct,
                isActive: isCharging,
                iconMotion: .none
            ) {
                FanHaptics.selection()
                store.selectedTab = .power
            }

        case .livePower:
            let powerStr = store.snapshot.battery.map { String(format: "%.2f W · %d mA", $0.powerW, $0.absoluteCurrentMa) } ?? "--"
            modeTile(
                icon: "gauge.with.dots.needle.33percent",
                title: "实时功耗",
                detail: powerStr,
                isActive: false,
                iconMotion: .none
            ) {
                FanHaptics.selection()
                store.selectedTab = .power
            }
        }
    }

    private var turboTileDetail: String {
        if store.snapshot.isTurboOn {
            if store.snapshot.turboRemainingSeconds > 0 {
                return "剩 \(store.snapshot.turboRemainingSeconds) 秒"
            }
            return "运行中"
        }
        return "已关闭"
    }

    private func modeTile(
        icon: String,
        title: String,
        detail: String,
        isActive: Bool,
        iconMotion: TileIconMotion,
        trailingPillText: String? = nil,
        bottomProgress: Double? = nil,
        onTrailingTap: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        // Strictly ONE unified architectural icon accent across all tiles with selective one-shot micro-animation.
        ZStack(alignment: .topTrailing) {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 12) {
                    InteractiveTileIconView(
                        icon: icon,
                        isActive: isActive,
                        motion: iconMotion
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isActive ? FanColor.textPrimary : FanColor.textPrimary.opacity(0.82))
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(isActive ? FanColor.textPrimary.opacity(0.68) : FanColor.textSecondary)
                            .lineLimit(1)
                            .monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(15)
                .overlay(alignment: .bottomLeading) {
                    if let progress = bottomProgress {
                        GeometryReader { geo in
                            Capsule()
                                .fill(FanColor.inkPrimary.opacity(0.42))
                                .frame(width: max(12, geo.size.width * progress), height: 2.5)
                        }
                        .frame(height: 2.5)
                        .padding(.horizontal, 15)
                        .padding(.bottom, 6)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(isActive ? FanColor.tileActiveSurface : FanColor.tileInactiveSurface)
                )
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(
                    color: isActive ? FanColor.cardShadow : .clear,
                    radius: isActive ? 14 : 0,
                    y: isActive ? 5 : 0
                )
            }
            .buttonStyle(TactileScaleButtonStyle())
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isActive)
            .accessibilityLabel("\(title)，\(detail)")

            if let trailingPillText, let onTrailingTap {
                Button(action: onTrailingTap) {
                    Text(trailingPillText)
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(isActive ? FanColor.textPrimary : FanColor.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isActive ? FanColor.elevatedSurface : FanColor.cardSurface.opacity(0.8))
                        .clipShape(Capsule())
                }
                .buttonStyle(TactileScaleButtonStyle())
                .padding(12)
                .accessibilityLabel("设置\(title)时长，当前 \(trailingPillText)")
            }
        }
    }

    // MARK: - Quiet Single-Line Endurance Strip (Clean, Zero Engineering Clutter)

    private var enduranceStatusPill: some View {
        let effective = store.snapshot.effectiveBatteryPercent
        let pct = effective?.percent
        let isCharging = store.snapshot.powerStatus?.chargeState == .charging
        let isLow = (pct ?? 100) <= 15 && !isCharging

        let runtimeText: String = {
            if isCharging { return "充电中" }
            if isLow { return "低电量" }
            if let bat = store.snapshot.battery,
               let mins = BatteryEstimator.estimatedRuntimeMinutes(
                   remainingMwh: bat.remainingMwh,
                   voltageMv: bat.voltageMv,
                   dischargeCurrentMa: bat.absoluteCurrentMa
               )
            {
                let h = mins / 60
                let m = mins % 60
                if h > 0 { return m > 0 ? "续航约 \(h) 小时 \(m) 分" : "续航约 \(h) 小时" }
                return "续航约 \(m) 分钟"
            }
            return store.snapshot.speedPercent == 0 ? "待机" : "运行中"
        }()

        return Button {
            FanHaptics.selection()
            store.selectedTab = .power
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isCharging ? "bolt.fill" : (isLow ? "battery.25percent" : "battery.75percent"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isCharging ? FanColor.chargingSage : (isLow ? FanColor.dangerRed : FanColor.textPrimary))

                if let pct {
                    Text("\(Int(pct.rounded()))%")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isLow ? FanColor.dangerRed : FanColor.textPrimary)
                }

                Circle()
                    .fill(FanColor.textTertiary.opacity(0.4))
                    .frame(width: 3, height: 3)

                Text(runtimeText)
                    .font(.footnote)
                    .foregroundStyle(isLow ? FanColor.dangerRed : FanColor.textSecondary)
                    .lineLimit(1)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(FanColor.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(FanColor.cardSurface)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(FanColor.borderSubtle, lineWidth: 0.6)
            )
            .shadow(color: FanColor.cardShadow, radius: 10, y: 4)
        }
        .buttonStyle(TactileScaleButtonStyle(scale: 0.985))
        .accessibilityLabel("查看详细电量与续航")
    }

    // MARK: - Disconnected & Connecting Minimal States

    private var disconnectedHeroView: some View {
        let btBlocked = store.adapterState == .poweredOff || store.adapterState == .unauthorized
        return VStack(spacing: 26) {
            Spacer().frame(height: 32)

            OrganicConnectionVesselView(
                mode: btBlocked ? .blocked : .idle,
                size: 146
            )

            VStack(spacing: 8) {
                Text(btBlocked ? "请开启蓝牙" : "连接风扇")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(FanColor.textPrimary)

                Text(btBlocked ? store.adapterState.statusMessage : "开机并靠近手机即可连接")
                    .font(.subheadline)
                    .foregroundStyle(FanColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }

            VStack(spacing: 12) {
                #if os(iOS)
                if store.adapterState == .unauthorized,
                   let url = URL(string: UIApplication.openSettingsURLString)
                {
                    Button {
                        UIApplication.shared.open(url)
                    } label: {
                        Text("前往系统设置开启")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FanColor.onInkPrimary)
                            .frame(maxWidth: 240)
                            .frame(height: 50)
                            .background(FanColor.inkPrimary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(TactileScaleButtonStyle())
                } else {
                    Button {
                        FanHaptics.impact(.light)
                        store.isScannerPresented = true
                    } label: {
                        Text("搜索风扇")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FanColor.onInkPrimary)
                            .frame(maxWidth: 240)
                            .frame(height: 50)
                            .background(FanColor.inkPrimary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(TactileScaleButtonStyle())
                }
                #else
                Button {
                    FanHaptics.impact(.light)
                    store.isScannerPresented = true
                } label: {
                    Text("搜索风扇")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FanColor.onInkPrimary)
                        .frame(maxWidth: 240)
                        .frame(height: 50)
                        .background(FanColor.inkPrimary)
                        .clipShape(Capsule())
                }
                .buttonStyle(TactileScaleButtonStyle())
                #endif

                if !btBlocked, let lastName = store.lastConnectedDeviceName, store.lastConnectedDeviceId != nil {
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
                    }
                    .buttonStyle(TactileScaleButtonStyle())
                }

                Button {
                    FanHaptics.selection()
                    Task { await store.switchToSimulatedModeAndConnect() }
                } label: {
                    Text("体验演示")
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
        return VStack(spacing: 26) {
            Spacer().frame(height: 48)

            OrganicConnectionVesselView(
                mode: .connecting,
                size: 152
            )

            VStack(spacing: 6) {
                Text("正在连接 \(displayName)")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(FanColor.textPrimary)

                Text(stage)
                    .font(.subheadline)
                    .foregroundStyle(FanColor.textSecondary)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.22), value: stage)
            }

            Button("取消") {
                FanHaptics.impact(.light)
                store.cancelConnecting()
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(FanColor.textSecondary)
            .padding(.horizontal, 30)
            .frame(height: 42)
            .background(FanColor.elevatedSurface)
            .clipShape(Capsule())
            .buttonStyle(TactileScaleButtonStyle())
            .padding(.top, 4)

            Spacer().frame(height: 56)
        }
        .frame(maxWidth: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }
}

// MARK: - Pure Ruler Timer Sheet (Compact, Clean Graphical Slider Only)

private struct TimerPickerSheet: View {
    @Bindable var store: FanAppStore
    @Environment(\.dismiss) private var dismiss
    @State private var minutes: Double = 0

    var body: some View {
        let intMins = Int(minutes.rounded())
        let primaryLabel = intMins == 0 ? "关闭" : ExpandableDurationControl.formatHumanDuration(intMins * 60)

        NavigationStack {
            VStack(spacing: 22) {
                VStack(spacing: 4) {
                    Text(primaryLabel)
                        .font(.system(size: 38, weight: .ultraLight, design: .rounded).monospacedDigit())
                        .foregroundStyle(intMins > 0 ? FanColor.textPrimary : FanColor.textTertiary)
                        .contentTransition(.numericText())
                    if intMins > 0 {
                        Text("到点自动停转")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                    }
                }
                .padding(.top, 10)

                TactileScaleRulerView(
                    value: $minutes,
                    range: 0...120,
                    step: 5,
                    majorInterval: 3,
                    tickSpacing: 14,
                    labelFormatter: { m in
                        let mins = Int(m.rounded())
                        if mins == 0 { return "关" }
                        if mins % 60 == 0 { return "\(mins / 60)h" }
                        return "\(mins)m"
                    },
                    onCommit: { finalMins in
                        Task { await store.setTimerSeconds(Int(finalMins.rounded()) * 60) }
                    }
                )

                Button {
                    FanHaptics.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        minutes = 0
                    }
                    Task { await store.setTimerSeconds(0) }
                } label: {
                    Text("关闭定时")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(intMins > 0 ? FanColor.textPrimary : FanColor.textTertiary)
                        .padding(.horizontal, 20)
                        .frame(height: 36)
                        .background(FanColor.elevatedSurface.opacity(intMins > 0 ? 1 : 0.45))
                        .clipShape(Capsule())
                }
                .buttonStyle(TactileScaleButtonStyle())
                .disabled(intMins == 0)

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 22)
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
        .presentationDetents([.height(290)])
    }
}

// MARK: - Pure Ruler Turbo Duration Sheet (Compact, Clean Graphical Slider Only)

private struct TurboDurationSheet: View {
    @Bindable var store: FanAppStore
    @Environment(\.dismiss) private var dismiss
    @State private var seconds: Double = 199

    var body: some View {
        let maxSec = max(60, store.snapshot.capabilities.turboTimeMaxSeconds)
        let intSec = Int(seconds.rounded())

        NavigationStack {
            VStack(spacing: 22) {
                VStack(spacing: 4) {
                    Text("\(intSec) 秒")
                        .font(.system(size: 38, weight: .ultraLight, design: .rounded).monospacedDigit())
                        .foregroundStyle(FanColor.textPrimary)
                        .contentTransition(.numericText())
                    Text("持续时长")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                }
                .padding(.top, 10)

                TactileScaleRulerView(
                    value: $seconds,
                    range: 10...Double(maxSec),
                    step: 10,
                    majorInterval: 6,
                    tickSpacing: 12,
                    labelFormatter: { s in "\(Int(s.rounded()))s" },
                    onCommit: { finalSec in
                        Task { await store.setTurboDuration(Int(finalSec.rounded())) }
                    }
                )

                Button {
                    FanHaptics.selection()
                    let defaultSec = min(maxSec, 199)
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        seconds = Double(defaultSec)
                    }
                    Task { await store.setTurboDuration(0) }
                } label: {
                    Text("恢复默认")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(FanColor.textSecondary)
                        .padding(.horizontal, 20)
                        .frame(height: 36)
                        .background(FanColor.elevatedSurface)
                        .clipShape(Capsule())
                }
                .buttonStyle(TactileScaleButtonStyle())

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 22)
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
        .presentationDetents([.height(290)])
    }
}

// MARK: - Unified Monochrome Home Control Tiles Editor Sheet (Zero Rainbow, Zero Heavy Borders)

private struct ControlTilesEditorSheet: View {
    @Bindable var store: FanAppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if store.visibleControlTiles.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "square.grid.2x2")
                                .font(.subheadline)
                                .foregroundStyle(FanColor.textTertiary)
                            Text("已隐藏全部快捷卡片，可从下方添加")
                                .font(.caption)
                                .foregroundStyle(FanColor.textSecondary)
                        }
                        .padding(.vertical, 6)
                        .listRowBackground(FanColor.cardSurface)
                    } else {
                        ForEach(store.visibleControlTiles) { tile in
                            HStack(spacing: 12) {
                                // Clean borderless soft-clay remove circle
                                Button {
                                    FanHaptics.selection()
                                    withAnimation(.snappy) {
                                        store.removeControlTile(tile)
                                    }
                                } label: {
                                    Image(systemName: "minus")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(FanColor.dangerRed)
                                        .frame(width: 24, height: 24)
                                        .background(FanColor.dangerRedBg)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(TactileScaleButtonStyle(scale: 0.90))
                                .accessibilityLabel("移除\(tile.title)")

                                // Unified monochrome architectural icon badge
                                Image(systemName: tile.iconName)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(FanColor.textPrimary)
                                    .frame(width: 34, height: 34)
                                    .background(FanColor.elevatedSurface)
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tile.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(FanColor.textPrimary)
                                    Text(tile.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(FanColor.textSecondary)
                                }
                            }
                            .padding(.vertical, 4)
                            .listRowBackground(FanColor.cardSurface)
                            .listRowSeparatorTint(FanColor.borderSubtle)
                        }
                        .onMove { source, destination in
                            store.moveControlTiles(from: source, to: destination)
                        }
                    }
                } header: {
                    HStack {
                        Text("已展示")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FanColor.textSecondary)
                        Spacer()
                        Text("按住右侧拖动排序")
                            .font(.caption2)
                            .foregroundStyle(FanColor.textTertiary)
                    }
                    .textCase(nil)
                    .padding(.bottom, 2)
                }

                if !store.availableControlTilesToAdd.isEmpty {
                    Section {
                        ForEach(store.availableControlTilesToAdd) { tile in
                            Button {
                                FanHaptics.selection()
                                withAnimation(.snappy) {
                                    store.addControlTile(tile)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: tile.iconName)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(FanColor.textSecondary)
                                        .frame(width: 34, height: 34)
                                        .background(FanColor.elevatedSurface)
                                        .clipShape(Circle())

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tile.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(FanColor.textPrimary)
                                        Text(tile.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(FanColor.textSecondary)
                                    }

                                    Spacer()

                                    // Clean borderless trailing add pill aligned with drag-handle column
                                    HStack(spacing: 3) {
                                        Image(systemName: "plus")
                                            .font(.system(size: 10, weight: .bold))
                                        Text("添加")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(FanColor.textPrimary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(FanColor.elevatedSurface)
                                    .clipShape(Capsule())
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(FanColor.cardSurface)
                            .listRowSeparatorTint(FanColor.borderSubtle)
                        }
                    } header: {
                        Text("可添加卡片")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FanColor.textSecondary)
                            .textCase(nil)
                            .padding(.bottom, 2)
                    }
                }
            }
            #if os(iOS)
            .environment(\.editMode, .constant(.active))
            #endif
            .scrollContentBackground(.hidden)
            .background(FanColor.sheetBackground)
            .navigationTitle("首页卡片")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("恢复默认") {
                        FanHaptics.selection()
                        withAnimation(.snappy) {
                            store.resetControlTilesToDefault()
                        }
                    }
                    .foregroundStyle(FanColor.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(32)
        .presentationBackground(FanColor.sheetBackground)
    }
}
