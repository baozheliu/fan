import FanDesignSystem
import FanDomain
import SwiftUI

public struct NaturalWindView: View {
    @Bindable var store: FanAppStore
    @State private var isDrawingEnabled = true
    @State private var isAdvancedExpanded = false
    @State private var isSaveAlertPresented = false
    @State private var newCurveName = ""
    @State private var isLibrarySheetPresented = false
    @State private var isImportSheetPresented = false
    @State private var isExportSheetPresented = false
    @State private var exportedJSONText = ""
    @State private var importJSONText = ""

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    heroCanvasCard
                    moodPresetsSection
                    advancedParametersDisclosure
                    libraryAndSyncCard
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
                TextField("给曲线起个名字（如：午休微风）", text: $newCurveName)
                Button("取消", role: .cancel) { newCurveName = "" }
                Button("保存") {
                    let name = newCurveName
                    newCurveName = ""
                    Task { await store.saveCurrentCurveToLibrary(name: name) }
                }
            }
            .sheet(isPresented: $isLibrarySheetPresented) {
                CurveLibrarySheet(store: store)
            }
            .sheet(isPresented: $isImportSheetPresented) {
                CurveImportSheet(importText: $importJSONText) { text in
                    store.importCurveJSON(text)
                }
            }
            .sheet(isPresented: $isExportSheetPresented) {
                CurveExportSheet(jsonText: exportedJSONText)
            }
        }
    }

    // MARK: - Hero Wind Studio Canvas

    private var heroCanvasCard: some View {
        let isRunning = store.snapshot.isNaturalWindOn

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("风感画板")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(FanColor.textPrimary)

                        if store.isSyncingCurveRealtime {
                            HStack(spacing: 4) {
                                ProgressView().controlSize(.mini).tint(FanColor.accent)
                                Text("同步中")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(FanColor.textSecondary)
                            }
                        } else if store.hasUnsavedCurveChanges {
                            Text("未存入")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(FanColor.textSecondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(FanColor.elevatedSurface)
                                .clipShape(Capsule())
                        }
                    }

                    Text("平均 \(store.draftCurve.averageIntensity)% · 循环 \(ExpandableDurationControl.formatHumanDuration(store.draftCurve.totalSeconds))")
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

                    Button(isDrawingEnabled ? "编辑中" : "已锁定") {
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
                height: 192,
                isDrawingEnabled: isDrawingEnabled,
                livePlaybackIndex: store.lockedNaturalWindIndex,
                liveSpeedPercent: isRunning ? store.snapshot.speedPercent : nil,
                onCommitPoints: { updatedPoints in
                    store.applyHandDrawnPoints(updatedPoints)
                }
            )

            // Primary Test / Sync Action Row
            HStack(spacing: 10) {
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
                            Text(isRunning ? "停止试吹" : "开始试吹")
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

                    Button {
                        Task { await store.writeDraftCurveToDevice() }
                    } label: {
                        Text("存入风扇")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(FanColor.textPrimary)
                            .padding(.horizontal, 18)
                            .frame(height: 44)
                            .background(FanColor.elevatedSurface)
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
                            Text("连接风扇后即可实时试吹")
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
        }
        .fanCard(padding: 18, cornerRadius: 24)
    }

    // MARK: - One-Tap Wind Mood Presets

    private var moodPresetsSection: some View {
        let presets: [(style: WindCurvePresetStyle, title: String, subtitle: String, icon: String)] = [
            (.gentle, "轻柔助眠", "安静低风", "moon.stars"),
            (.balanced, "林间微风", "自然起伏", "leaf"),
            (.strong, "夏日清风", "强劲畅爽", "wind"),
        ]

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabelView("快速预设")
                Button {
                    store.regenerateCurveFromConfig()
                } label: {
                    Label("换一条", systemImage: "shuffle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(FanColor.textSecondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                ForEach(presets, id: \.style) { preset in
                    let isSelected = store.curveGeneratorConfig.style == preset.style
                    Button {
                        store.applyPresetStyle(preset.style)
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: preset.icon)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(isSelected ? FanColor.onInkPrimary : FanColor.textPrimary)
                                .frame(width: 32, height: 32)
                                .background(isSelected ? FanColor.onInkPrimary.opacity(0.15) : FanColor.elevatedSurface)
                                .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isSelected ? FanColor.onInkPrimary : FanColor.textPrimary)
                                Text(preset.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(isSelected ? FanColor.onInkPrimary.opacity(0.72) : FanColor.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(isSelected ? FanColor.inkPrimary : FanColor.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(isSelected ? Color.clear : FanColor.borderSubtle, lineWidth: 0.65)
                        )
                        .shadow(color: FanColor.cardShadow, radius: 8, y: 4)
                    }
                    .buttonStyle(TactileScaleButtonStyle())
                }
            }
        }
    }

    // MARK: - Progressive Disclosure: Fine-Tuning Parameters

    private var advancedParametersDisclosure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                FanHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    isAdvancedExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline)
                        .foregroundStyle(FanColor.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(FanColor.elevatedSurface)
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text("精细调节")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FanColor.textPrimary)
                        Text("风速范围 \(max(store.minimumAllowedCurveBound, store.curveGeneratorConfig.lowerBound))%–\(store.curveGeneratorConfig.upperBound)% · 起伏与阵风")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Image(systemName: isAdvancedExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(FanColor.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isAdvancedExpanded {
                VStack(alignment: .leading, spacing: 16) {
                    Divider().overlay(FanColor.borderSubtle).padding(.top, 14)

                    let minFloor = store.minimumAllowedCurveBound
                    HStack(spacing: 10) {
                        boundStepperCard(
                            title: "最低风速",
                            value: $store.curveGeneratorConfig.lowerBound,
                            range: minFloor...max(minFloor, min(store.curveGeneratorConfig.upperBound, 99))
                        )
                        boundStepperCard(
                            title: "最高风速",
                            value: $store.curveGeneratorConfig.upperBound,
                            range: max(store.curveGeneratorConfig.lowerBound, 1)...100
                        )
                    }

                    if !store.isAlwaysOnBluetoothEnabled {
                        Text("当前停转会自动休眠，最低风速已锁定 ≥ 1% 以防断连。如需 0% 停顿，请在「设置」开启「停转后保持连接」。")
                            .font(.caption)
                            .foregroundStyle(FanColor.textSecondary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("超出范围时")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(FanColor.textSecondary)
                        Picker("超出范围时", selection: $store.curveGeneratorConfig.boundsMode) {
                            ForEach(WindCurveBoundsMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        Text(store.curveGeneratorConfig.boundsMode.subtitle)
                            .font(.caption2)
                            .foregroundStyle(FanColor.textTertiary)
                    }

                    Divider().overlay(FanColor.borderSubtle)

                    sliderRow(title: "基准风速", value: $store.curveGeneratorConfig.baseIntensity, range: 10...90, unit: "%")
                    sliderRow(title: "起伏幅度", value: $store.curveGeneratorConfig.amplitude, range: 0...45, unit: "%")
                    sliderRow(title: "起伏次数", value: $store.curveGeneratorConfig.frequency, range: 1...10, unit: "次")
                    sliderRow(title: "自然随机", value: $store.curveGeneratorConfig.jitter, range: 0...25, unit: "%")
                    sliderRow(title: "阵风强弱", value: $store.curveGeneratorConfig.gustStrength, range: 0...40, unit: "%")
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    private func boundStepperCard(title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(FanColor.textSecondary)
                Spacer()
                Text("\(max(range.lowerBound, min(range.upperBound, value.wrappedValue)))%")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(FanColor.textPrimary)
            }
            Stepper("", value: value, in: range)
                .labelsHidden()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FanColor.elevatedSurface.opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        unit: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(FanColor.textPrimary)
                Spacer()
                Text("\(Int(value.wrappedValue.rounded())) \(unit)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(FanColor.accent)
            }
            Slider(value: value, in: range, step: 1) { editing in
                if !editing {
                    store.curveGeneratorConfig.style = .custom
                    store.regenerateCurveFromConfig()
                }
            }
            .tint(FanColor.accent)
        }
    }

    // MARK: - Library & Device Management

    private var libraryAndSyncCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabelView("曲线管理")

            HStack(spacing: 10) {
                compactActionButton("收藏曲线", icon: "bookmark") {
                    newCurveName = ""
                    isSaveAlertPresented = true
                }
                compactActionButton("我的曲线 (\(store.savedCurves.count))", icon: "tray.full") {
                    isLibrarySheetPresented = true
                }
            }

            HStack(spacing: 10) {
                compactActionButton("导出分享", icon: "square.and.arrow.up") {
                    exportedJSONText = store.exportDraftCurveJSON()
                    isExportSheetPresented = true
                }
                compactActionButton("导入曲线", icon: "square.and.arrow.down") {
                    importJSONText = ""
                    isImportSheetPresented = true
                }
            }

            Divider().overlay(FanColor.borderSubtle)

            HStack(spacing: 10) {
                Button {
                    Task { await store.restoreDefaultCurveOnDevice() }
                } label: {
                    Text("恢复出厂曲线")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(FanColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(FanColor.elevatedSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(TactileScaleButtonStyle())

                Button {
                    Task { await store.restoreCurveFromDevice() }
                } label: {
                    Text("读取风扇当前曲线")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(store.connectionState.isConnected ? FanColor.textPrimary : FanColor.textTertiary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(FanColor.elevatedSurface.opacity(store.connectionState.isConnected ? 1 : 0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(TactileScaleButtonStyle())
                .disabled(!store.connectionState.isConnected)
            }
        }
        .fanCard(padding: 18, cornerRadius: 22)
    }

    private func compactActionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            FanHaptics.selection()
            action()
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(FanColor.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(FanColor.elevatedSurface.opacity(0.8))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(TactileScaleButtonStyle())
    }
}

// MARK: - Sheets

private struct CurveLibrarySheet: View {
    @Bindable var store: FanAppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.savedCurves.isEmpty {
                    ContentUnavailableView(
                        "还没有收藏曲线",
                        systemImage: "wind",
                        description: Text("在画板上调出喜欢的风感后，点击「收藏曲线」即可保存到这里。")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(store.savedCurves) { item in
                        Button {
                            store.loadCurveFromLibrary(item)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name)
                                        .font(.headline)
                                        .foregroundStyle(FanColor.textPrimary)
                                    Text("平均风速 \(item.asNaturalWindCurve.averageIntensity)% · \(ExpandableDurationControl.formatHumanDuration(item.totalSeconds))")
                                        .font(.caption)
                                        .foregroundStyle(FanColor.textSecondary)
                                }
                                Spacer()
                                Text("使用")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FanColor.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(FanColor.elevatedSurface)
                                    .clipShape(Capsule())
                            }
                            .padding(.vertical, 4)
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
            .scrollContentBackground(.hidden)
            .background(FanColor.canvasBackground)
            .navigationTitle("我的曲线")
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
                Text("粘贴分享得到的曲线数据（JSON 格式或 128 个风速数值）")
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
