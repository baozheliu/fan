import FanDesignSystem
import SwiftUI

/// Root feature container using native SwiftUI `TabView` with adaptive Nordic Ceramic styling.
public struct FanRootView: View {
    @Bindable var store: FanAppStore
    @Environment(\.scenePhase) private var scenePhase

    public init(store: FanAppStore) {
        self.store = store
    }

    public var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $store.selectedTab) {
                ControlView(store: store)
                    .tabItem {
                        Label(FanAppStore.AppTab.control.title, systemImage: FanAppStore.AppTab.control.iconName)
                    }
                    .tag(FanAppStore.AppTab.control)

                NaturalWindView(store: store)
                    .tabItem {
                        Label(FanAppStore.AppTab.naturalWind.title, systemImage: FanAppStore.AppTab.naturalWind.iconName)
                    }
                    .tag(FanAppStore.AppTab.naturalWind)

                PowerView(store: store)
                    .tabItem {
                        Label(FanAppStore.AppTab.power.title, systemImage: FanAppStore.AppTab.power.iconName)
                    }
                    .tag(FanAppStore.AppTab.power)

                SettingsView(store: store)
                    .tabItem {
                        Label(FanAppStore.AppTab.settings.title, systemImage: FanAppStore.AppTab.settings.iconName)
                    }
                    .tag(FanAppStore.AppTab.settings)
            }
            .tint(FanColor.inkPrimary)

            if let toast = store.activeToast {
                ToastBannerView(toast: toast)
                    .padding(.top, 12)
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(100)
            }
        }
        .sheet(isPresented: $store.isScannerPresented) {
            DeviceScannerSheet(store: store)
        }
        .onChange(of: scenePhase) { _, newPhase in
            Task {
                await store.setSceneActive(newPhase == .active)
            }
        }
    }
}
