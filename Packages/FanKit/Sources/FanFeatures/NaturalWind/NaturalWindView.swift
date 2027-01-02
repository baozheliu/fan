import FanDesignSystem
import FanDomain
import SwiftUI

public struct NaturalWindView: View {
    @Bindable var store: FanAppStore
    @Namespace private var modeNamespace

    private enum StudioMode: String, CaseIterable, Identifiable {
        case presets = "场景预设"
        case sculpt = "风感塑形"
        var id: String { rawValue }
    }

    @State private var studioMode: StudioMode = .presets
    @State private var isDrawingEnabled = true
    @State private var isLibraryHubPresented = false
    @State private var isSaveAlertPresented = false
    @State private var newCurveName = ""
    @State private var isImportSheetPresented = false
    @State private var isExportSheetPresented = false
    @State private var exportedJSONText = ""
    @State private var importJSONText = ""
    @State private var shuffleTick = 0

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    heroCanvasCard
                    studioModeSwitcher

                    if studioMode == .presets {
                        moodPresetsSection
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                    } else {
                        graphicalSculptorCard
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }
            .contentMargins(.bottom, 28, for: .scrollContent)
            .background(FanColor.canvasBackground.ignoresSafeArea())
            .navigationTitle("自然风")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        FanHaptics.selection()
                        isLibraryHubPresented = true
                    } label: {
                        Image(systemName: "bookmark")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                    }
                    .accessibilityLabel("我的曲线与管理")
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
            .alert("收藏当前曲线", isPresented: $isSaveAlertPresented) {
                TextField("起个名字（如：午休微风）", text: $newCurveName)
                Button("取消", role: .cancel) { newCurveName = "" }
                Button("保存") {
                    let name = newCurveName
                    newCurveName = ""
                    Task { await store.saveCurrentCurveToLibrary(name: name) }
                }
            }
            .sheet(isPresented: $isLibraryHubPresented) {
                CurveLibraryHubSheet(
                    store: store,
                    onSaveCurrent: {
                        newCurveName = ""
                        isSaveAlertPresented = true
                    },
                    onExport: {
                        exportedJSONText = store.exportDraftCurveJSON()
                        isExportSheetPresented = true
                    },
                    onImport: {
                        importJSONText = ""
                        isImportSheetPresented = true
                    }
                )
            }
            .sheet(isPresented: $isImportSheetPresented) {
                CurveImportSheet(importText: $importJSONText) { text in
                    store.importCurveJSON(text)
                }
            }
            .sheet(isPresented: $isExportSheetPresented) {
                CurveExportSheet(jsonText: exportedJSONText)
            }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--mode-sculpt") {
                    studioMode = .sculpt
                }
            }
            #endif
        }
    }

    // MARK: - Single Unified Hero Wind Canvas (Auto-Save, Zero Duplicate Metrics)

    private var heroCanvasCard: some View {
        let isRunning = store.snapshot.isNaturalWindOn
        let pts = store.draftCurve.points
        let minP = pts.min() ?? 0
        let maxP = pts.max() ?? 0

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("风感曲线")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(FanColor.textPrimary)

                        if store.isSyncingCurveRealtime {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(FanColor.inkPrimary)
                        }
                    }

                    Text("\(minP)% – \(maxP)% · 均 \(store.draftCurve.averageIntensity)% · \(ExpandableDurationControl.formatHumanDuration(store.draftCurve.totalSeconds))")
                        .font(.caption)
                        .foregroundStyle(FanColor.textSecondary)
                        .monospacedDigit()
                }

                Spacer()

                HStack(spacing: 6) {
                    if store.canUndoCurveEdit {
                        Button("撤销") {
                            store.undoLastCurveEdit()
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(FanColor.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(FanColor.elevatedSurface)
                        .clipShape(Capsule())
                        .buttonStyle(TactileScaleButtonStyle())
                    }

                    Button("柔化") {
                        store.smoothDraftCurve()
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(FanColor.textPrimary)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(FanColor.elevatedSurface)
                    .clipShape(Capsule())
                    .buttonStyle(TactileScaleButtonStyle())

                    Button(isDrawingEnabled ? "手绘" : "锁定") {
                        isDrawingEnabled.toggle()
                        FanHaptics.selection()
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isDrawingEnabled ? FanColor.onInkPrimary : FanColor.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(isDrawingEnabled ? FanColor.inkPrimary : FanColor.elevatedSurface)
                    .clipShape(Capsule())
                    .buttonStyle(TactileScaleButtonStyle())
                }
            }

            InteractiveCurveCanvas(
                points: store.draftCurve.points,
                minValue: max(store.minimumAllowedCurveBound, store.curveGeneratorConfig.lowerBound),
                maxValue: store.curveGeneratorConfig.upperBound,
                height: 174,
                isDrawingEnabled: isDrawingEnabled,
                livePlaybackIndex: store.lockedNaturalWindIndex,
                liveSpeedPercent: isRunning ? store.snapshot.speedPercent : nil,
                onCommitPoints: { updatedPoints in
                    store.applyHandDrawnPoints(updatedPoints)
                }
            )

            // Single clean primary CTA (curve auto-syncs silently in background)
            if store.connectionState.isConnected {
                Button {
                    Task { await store.writeCurveAndToggleNaturalWindTest() }
                } label: {
                    HStack(spacing: 6) {
                        if store.isBusy {
                            ProgressView()
                                .tint(isRunning ? FanColor.textPrimary : FanColor.onInkPrimary)
                                .controlSize(.small)
                        } else {
                            Image(systemName: isRunning ? "stop.fill" : "play.fill")
                                .font(.caption.weight(.bold))
                        }
                        Text(isRunning ? "停止" : "试吹")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(isRunning ? FanColor.textPrimary : FanColor.onInkPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(isRunning ? FanColor.elevatedSurface : FanColor.inkPrimary)
                    .clipShape(Capsule())
                }
                .buttonStyle(TactileScaleButtonStyle())
                .disabled(store.isBusy)
            } else {
                Button {
                    store.isScannerPresented = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                        Text("连接后可试吹")
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(FanColor.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(FanColor.elevatedSurface)
                    .clipShape(Capsule())
                }
                .buttonStyle(TactileScaleButtonStyle())
            }
        }
        .fanCard(padding: 18, cornerRadius: 24)
    }

    // MARK: - Segmented Mode Switch (Presets vs Sculptor — Directly Below Unified Canvas)

    private var studioModeSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(StudioMode.allCases) { mode in
                let isSelected = studioMode == mode
                Button {
                    FanHaptics.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        studioMode = mode
                    }
                } label: {
                    Text(mode.rawValue)
                        .font(.footnote.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? FanColor.textPrimary : FanColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(FanColor.tileActiveSurface)
                                    .shadow(color: FanColor.cardShadow, radius: 4, y: 1)
                                    .matchedGeometryEffect(id: "windStudioMode", in: modeNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3.5)
        .background(FanColor.recessedWellSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Mode 1: One-Tap Mood Presets (Aligned with Home Control Tile Selected Aesthetics + Micro-Motion)

    private var moodPresetsSection: some View {
        let presets: [(style: WindCurvePresetStyle, title: String, subtitle: String, icon: String, motion: TileIconMotion)] = [
            (.gentle, "轻柔助眠", "轻柔低风", "moon.stars", .celestial),
            (.balanced, "林间微风", "柔和起伏", "leaf", .organic),
            (.strong, "夏日清风", "强劲送风", "wind", .breeze),
        ]

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ForEach(presets, id: \.style) { preset in
                    let isSelected = store.curveGeneratorConfig.style == preset.style
                    Button {
                        store.applyPresetStyle(preset.style)
                    } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            InteractiveTileIconView(
                                icon: preset.icon,
                                isActive: isSelected,
                                motion: preset.motion
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isSelected ? FanColor.textPrimary : FanColor.textPrimary.opacity(0.82))
                                Text(preset.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(isSelected ? FanColor.textPrimary.opacity(0.68) : FanColor.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(isSelected ? FanColor.tileActiveSurface : FanColor.tileInactiveSurface)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(
                            color: isSelected ? FanColor.cardShadow : .clear,
                            radius: isSelected ? 14 : 0,
                            y: isSelected ? 5 : 0
                        )
                    }
                    .buttonStyle(TactileScaleButtonStyle())
                    .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isSelected)
                }
            }

            Button {
                shuffleTick += 1
                store.regenerateCurveFromConfig()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "shuffle")
                        .symbolEffect(.bounce, value: shuffleTick)
                    Text("换一条")
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(FanColor.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(FanColor.cardSurface)
                .clipShape(Capsule())
            }
            .buttonStyle(TactileScaleButtonStyle())
        }
    }

    // MARK: - Mode 2: Intuitive Graphical Wind Sculptor (Zero Sliders, Directly Morphs Main Canvas!)

    private var graphicalSculptorCard: some View {
        let minFloor = store.minimumAllowedCurveBound

        return VStack(alignment: .leading, spacing: 18) {
            // 1. Axis-Guided 2D Wind Pad
            WindFieldXYPadView(
                baseIntensity: $store.curveGeneratorConfig.baseIntensity,
                amplitude: $store.curveGeneratorConfig.amplitude,
                onLiveChange: { store.previewCurveFromConfig() },
                onCommit: { store.regenerateCurveFromConfig() }
            )

            // 2. 4-Beat Graphical Wave Rhythm Picker
            WaveRhythmPickerView(
                frequency: $store.curveGeneratorConfig.frequency,
                onLiveChange: { store.previewCurveFromConfig() },
                onCommit: { store.regenerateCurveFromConfig() }
            )

            // 3. Dual Tap-or-Swipe Graphical Step-Meter Cards (Replaces Unintuitive Vertical Knobs!)
            HStack(spacing: 10) {
                GraphicalStepMeterCard(
                    title: "突来阵风",
                    levels: [
                        ("无", 0),
                        ("轻柔", 12),
                        ("适中", 24),
                        ("明显", 38),
                    ],
                    value: $store.curveGeneratorConfig.gustStrength,
                    onLiveChange: { store.previewCurveFromConfig() },
                    onCommit: { store.regenerateCurveFromConfig() }
                )

                GraphicalStepMeterCard(
                    title: "自然变化",
                    levels: [
                        ("规整", 0),
                        ("柔和", 6),
                        ("自然", 14),
                        ("随性", 24),
                    ],
                    value: $store.curveGeneratorConfig.jitter,
                    onLiveChange: { store.previewCurveFromConfig() },
                    onCommit: { store.regenerateCurveFromConfig() }
                )
            }

            // 4. Dual-Thumb Wind Range Corridor Bar (Proportional Scale by Default)
            WindRangeBandBarView(
                lowerBound: $store.curveGeneratorConfig.lowerBound,
                upperBound: $store.curveGeneratorConfig.upperBound,
                minAllowedFloor: minFloor,
                onCommit: {
                    store.curveGeneratorConfig.boundsMode = .scale
                    store.regenerateCurveFromConfig()
                }
            )
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }
}

// MARK: - Curve Library & Tools Hub Sheet (Cleanly Tucked in Toolbar)

private struct CurveLibraryHubSheet: View {
    @Bindable var store: FanAppStore
    let onSaveCurrent: () -> Void
    let onExport: () -> Void
    let onImport: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("快捷操作") {
                    Button {
                        dismiss()
                        onSaveCurrent()
                    } label: {
                        Label("收藏当前曲线", systemImage: "bookmark.fill")
                            .foregroundStyle(FanColor.textPrimary)
                    }
                    .listRowBackground(FanColor.cardSurface)

                    Button {
                        dismiss()
                        onExport()
                    } label: {
                        Label("导出分享曲线", systemImage: "square.and.arrow.up")
                            .foregroundStyle(FanColor.textPrimary)
                    }
                    .listRowBackground(FanColor.cardSurface)

                    Button {
                        dismiss()
                        onImport()
                    } label: {
                        Label("导入外部曲线", systemImage: "square.and.arrow.down")
                            .foregroundStyle(FanColor.textPrimary)
                    }
                    .listRowBackground(FanColor.cardSurface)

                    Button {
                        Task {
                            await store.restoreDefaultCurveOnDevice()
                            dismiss()
                        }
                    } label: {
                        Label("恢复出厂曲线", systemImage: "arrow.counterclockwise")
                            .foregroundStyle(FanColor.textPrimary)
                    }
                    .listRowBackground(FanColor.cardSurface)

                    if store.connectionState.isConnected {
                        Button {
                            Task {
                                await store.restoreCurveFromDevice()
                                dismiss()
                            }
                        } label: {
                            Label("读取风扇当前曲线", systemImage: "arrow.down.circle")
                                .foregroundStyle(FanColor.textPrimary)
                        }
                        .listRowBackground(FanColor.cardSurface)
                    }
                }

                Section("已收藏（\(store.savedCurves.count)）") {
                    if store.savedCurves.isEmpty {
                        Text("暂无收藏曲线")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                            .listRowBackground(FanColor.cardSurface)
                    } else {
                        ForEach(store.savedCurves) { item in
                            Button {
                                store.loadCurveFromLibrary(item)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(FanColor.textPrimary)
                                        Text("均速 \(item.asNaturalWindCurve.averageIntensity)% · \(ExpandableDurationControl.formatHumanDuration(item.totalSeconds))")
                                            .font(.caption)
                                            .foregroundStyle(FanColor.textSecondary)
                                    }
                                    Spacer()
                                    Text("使用")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(FanColor.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(FanColor.elevatedSurface)
                                        .clipShape(Capsule())
                                }
                            }
                            .listRowBackground(FanColor.cardSurface)
                            .swipeActions {
                                Button(role: .destructive) {
                                    Task { await store.deleteSavedCurve(id: item.id) }
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FanColor.canvasBackground)
            .navigationTitle("曲线库")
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

private struct CurveExportSheet: View {
    let jsonText: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ScrollView {
                    Text(jsonText)
                        .font(.caption.monospaced())
                        .foregroundStyle(FanColor.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                .background(FanColor.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(FanColor.borderSubtle, lineWidth: 0.65)
                )

                ShareLink(item: jsonText) {
                    Label("分享给朋友或保存文件", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FanColor.onInkPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(FanColor.inkPrimary)
                        .clipShape(Capsule())
                }
            }
            .padding(20)
            .background(FanColor.canvasBackground.ignoresSafeArea())
            .navigationTitle("导出风速曲线")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct CurveImportSheet: View {
    @Binding var importText: String
    let onImport: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("粘贴曲线 JSON 或 128 个风速值")
                    .font(.caption)
                    .foregroundStyle(FanColor.textSecondary)

                TextEditor(text: $importText)
                    .font(.caption.monospaced())
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(FanColor.cardSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(FanColor.borderSubtle, lineWidth: 0.65)
                    )
            }
            .padding(20)
            .background(FanColor.canvasBackground.ignoresSafeArea())
            .navigationTitle("导入风速曲线")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        onImport(importText)
                        dismiss()
                    }
                }
            }
        }
    }
}
