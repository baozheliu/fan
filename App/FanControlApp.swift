import FanBLE
import FanDomain
import FanFeatures
import FanPersistence
import SwiftData
import SwiftUI

@main
struct FanControlApp: App {
    @State private var store: FanAppStore

    init() {
        let logURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ble_trace.log")

        let liveTransport = CoreBluetoothTransport()
        let liveClient = FanBLEClient(transport: liveTransport, logFileURL: logURL)

        let mockConfig = MockBLETransport.Configuration(
            simulateCharging: ProcessInfo.processInfo.arguments.contains("--demo-charging")
        )
        let mockTransport = MockBLETransport(configuration: mockConfig)
        let simulatedClient = FanBLEClient(transport: mockTransport)

        let container: ModelContainer
        if let persistent = try? SwiftDataCurveRepository.makeContainer(inMemory: false) {
            container = persistent
        } else {
            container = try! SwiftDataCurveRepository.makeContainer(inMemory: true)
        }
        let curveRepo = SwiftDataCurveRepository(modelContainer: container)
        let prefs = UserDefaultsPreferencesStore()

        self._store = State(initialValue: FanAppStore(
            liveClient: liveClient,
            simulatedClient: simulatedClient,
            curveRepository: curveRepo,
            preferencesStore: prefs
        ))
    }

    var body: some Scene {
        WindowGroup {
            FanRootView(store: store)
                #if DEBUG
                .task {
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("--demo-connecting") {
                        try? await Task.sleep(for: .milliseconds(350))
                        store.enterDebugConnectingPreview(deviceName: "W96D", stage: "正在同步风扇状态…")
                    } else if args.contains("--demo-preview") {
                        await store.switchToSimulatedModeAndConnect()
                        if args.contains("--demo-high-speed") {
                            await store.setGear(4)
                        }
                        if args.contains("--demo-multi-active") {
                            await store.setNaturalWind(true)
                            await store.setTimerSeconds(3600)
                            await store.setLight(false)
                        }
                        if args.contains("--tab-wind") {
                            store.selectedTab = .naturalWind
                        } else if args.contains("--tab-power") {
                            store.selectedTab = .power
                        } else if args.contains("--tab-settings") {
                            store.selectedTab = .settings
                        }
                    }
                }
                #endif
        }
    }
}
