import FanDesignSystem
import FanDomain
import SwiftUI

/// Root feature container using native SwiftUI `TabView` (iOS 26 Liquid Glass navigation bar)
/// paired with bespoke `@3x` custom vector template icons.
public struct FanRootView: View {
    @Bindable var store: FanAppStore
    @Environment(\.scenePhase) private var scenePhase

    public init(store: FanAppStore) {
        self.store = store
    }

    private var liveBatteryLevel: Double {
        guard store.connectionState.isConnected,
              let pct = store.snapshot.effectiveBatteryPercent?.percent
        else { return 0.72 }
        return pct / 100.0
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $store.selectedTab) {
                ControlView(store: store)
                    .tabItem {
                        Label {
                            Text(FanAppStore.AppTab.control.title)
                        } icon: {
                            FanTabIcon.turbine.templateImage
                        }
                    }
                    .tag(FanAppStore.AppTab.control)

                NaturalWindView(store: store)
                    .tabItem {
                        Label {
                            Text(FanAppStore.AppTab.naturalWind.title)
                        } icon: {
                            FanTabIcon.breeze.templateImage
                        }
                    }
                    .tag(FanAppStore.AppTab.naturalWind)

                PowerView(store: store)
                    .tabItem {
                        Label {
                            Text(FanAppStore.AppTab.power.title)
                        } icon: {
                            FanTabIcon.battery(level: liveBatteryLevel).templateImage
                        }
                    }
                    .tag(FanAppStore.AppTab.power)

                SettingsView(store: store)
                    .tabItem {
                        Label {
                            Text(FanAppStore.AppTab.settings.title)
                        } icon: {
                            FanTabIcon.tuner.templateImage
                        }
                    }
                    .tag(FanAppStore.AppTab.settings)
            }
            .tint(FanColor.inkPrimary)

            if let toast = store.activeToast {
                ToastBannerView(toast: toast)
                    .padding(.bottom, 74)
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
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
