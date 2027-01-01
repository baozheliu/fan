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

        let mockTransport = MockBLETransport()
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
                    if ProcessInfo.processInfo.arguments.contains("--demo-preview") {
                        await store.switchToSimulatedModeAndConnect()
                        if ProcessInfo.processInfo.arguments.contains("--tab-wind") {
                            store.selectedTab = .naturalWind
                        } else if ProcessInfo.processInfo.arguments.contains("--tab-power") {
                            store.selectedTab = .power
                        } else if ProcessInfo.processInfo.arguments.contains("--tab-settings") {
                            store.selectedTab = .settings
                        }
                    }
                }
                #endif
        }
    }
}
