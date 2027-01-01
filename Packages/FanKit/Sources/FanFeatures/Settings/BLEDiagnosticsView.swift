import FanDesignSystem
import FanDomain
import SwiftUI

/// Built-in GATT trace viewer and raw-byte hex dumper for verifying V2.0 hardware characteristics.
public struct BLEDiagnosticsView: View {
    @Bindable var store: FanAppStore

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                actionsBar
                characteristicsDumpSection
                traceLogSection
            }
            .padding(20)
        }
        .background(FanColor.canvasBackground.ignoresSafeArea())
        .navigationTitle("蓝牙通信日志")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            store.startObservingTraces()
        }
        .onDisappear {
            store.stopObservingTraces()
        }
    }

    private var actionsBar: some View {
        HStack(spacing: 10) {
            Button {
                Task { await store.runCharacteristicDump() }
            } label: {
                HStack(spacing: 6) {
                    if store.isDumpingCharacteristics {
                        ProgressView().tint(FanColor.onInkPrimary).controlSize(.small)
                    } else {
                        Image(systemName: "waveform.and.magnifyingglass")
                    }
                    Text("读取设备特征")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(FanColor.onInkPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(store.connectionState.isConnected ? FanColor.inkPrimary : FanColor.textTertiary)
                .clipShape(Capsule())
            }
            .buttonStyle(TactileScaleButtonStyle())
            .disabled(!store.connectionState.isConnected || store.isDumpingCharacteristics)

            ShareLink(item: store.formattedDiagnosticsReport()) {
                Label("导出", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(FanColor.textPrimary)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .background(FanColor.cardSurface)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(FanColor.borderSubtle, lineWidth: 0.75))
            }
        }
    }

    private var characteristicsDumpSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabelView("特征原始快照 (\(store.characteristicDumps.count))")

            if store.characteristicDumps.isEmpty {
                Text("连接设备后点击「读取设备特征」，可查看 FFD1、FFD4、FFF7 等原始字节。")
                    .font(.caption)
                    .foregroundStyle(FanColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fanCard(padding: 14, cornerRadius: 16)
            } else {
                VStack(spacing: 8) {
                    ForEach(store.characteristicDumps) { dump in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(dump.serviceUUID) / \(dump.characteristicUUID)")
                                    .font(.caption.weight(.bold).monospaced())
                                    .foregroundStyle(FanColor.accent)
                                Text("[\(dump.propertiesSummary)]")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(FanColor.textTertiary)
                                Spacer()
                                Text("\(dump.byteCount) B")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(FanColor.textSecondary)
                            }
                            if let error = dump.error {
                                Text(error)
                                    .font(.caption2)
                                    .foregroundStyle(FanColor.dangerRed)
                            } else {
                                Text(dump.hexString)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(FanColor.textPrimary)
                                    .textSelection(.enabled)
                                if !dump.asciiPreview.isEmpty {
                                    Text("ASCII: \(dump.asciiPreview)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(FanColor.textTertiary)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fanCard(padding: 12, cornerRadius: 14)
                    }
                }
            }
        }
    }

    private var traceLogSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabelView("通信记录 (\(store.traces.count)/200)")

            if store.traces.isEmpty {
                Text("暂无通信记录")
                    .font(.caption)
                    .foregroundStyle(FanColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fanCard(padding: 14, cornerRadius: 16)
            } else {
                VStack(spacing: 6) {
                    ForEach(store.traces.reversed().prefix(60)) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(entry.direction.rawValue)
                                    .font(.caption2.weight(.bold).monospaced())
                                    .foregroundStyle(color(for: entry))
                                Text(entry.characteristicUUID)
                                    .font(.caption2.weight(.semibold).monospaced())
                                    .foregroundStyle(FanColor.textPrimary)
                                Text(entry.summary)
                                    .font(.caption2)
                                    .foregroundStyle(FanColor.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                                if entry.durationMs > 0 {
                                    Text(String(format: "%.0fms", entry.durationMs))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(FanColor.textTertiary)
                                }
                            }
                            if !entry.hexPayload.isEmpty {
                                Text(entry.hexPayload)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(FanColor.textTertiary)
                                    .lineLimit(2)
                            }
                            if let err = entry.errorMessage {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(FanColor.dangerRed)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(FanColor.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(FanColor.borderSubtle, lineWidth: 0.5)
                        )
                    }
                }
            }
        }
    }

    private func color(for entry: BLETraceEntry) -> Color {
        if entry.errorMessage != nil { return FanColor.dangerRed }
        switch entry.direction {
        case .read: return FanColor.accent
        case .write: return FanColor.curveGreen
        case .notify: return FanColor.warningAmber
        case .lifecycle: return FanColor.textSecondary
        }
    }
}
