import FanDomain
import Foundation

public final class UserDefaultsPreferencesStore: PreferencesStoreProtocol, @unchecked Sendable {
    private enum Key {
        static let dashboardMetrics = "fancontrol.dashboard.metrics.v1"
        static let controlTiles = "fancontrol.control.tiles.v1"
        static let lastDeviceId = "fancontrol.ble.lastDeviceId.v1"
        static let lastDeviceName = "fancontrol.ble.lastDeviceName.v1"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadDashboardMetrics() -> [DashboardMetricKind] {
        guard let data = defaults.data(forKey: Key.dashboardMetrics),
              let decoded = try? JSONDecoder().decode([DashboardMetricKind].self, from: data),
              !decoded.isEmpty
        else {
            return DashboardMetricKind.defaultSelection
        }
        return Array(decoded.prefix(4))
    }

    public func saveDashboardMetrics(_ metrics: [DashboardMetricKind]) {
        let trimmed = Array(metrics.prefix(4))
        if let data = try? JSONEncoder().encode(trimmed) {
            defaults.set(data, forKey: Key.dashboardMetrics)
        }
    }

    public func loadControlTiles() -> [ControlTileKind] {
        guard let data = defaults.data(forKey: Key.controlTiles),
              let decoded = try? JSONDecoder().decode([ControlTileKind].self, from: data)
        else {
            return ControlTileKind.defaultOrder
        }
        return decoded
    }

    public func saveControlTiles(_ tiles: [ControlTileKind]) {
        if let data = try? JSONEncoder().encode(tiles) {
            defaults.set(data, forKey: Key.controlTiles)
        }
    }

    public func loadLastConnectedDeviceId() -> UUID? {
        guard let raw = defaults.string(forKey: Key.lastDeviceId) else { return nil }
        return UUID(uuidString: raw)
    }

    public func saveLastConnectedDeviceId(_ id: UUID?) {
        if let id {
            defaults.set(id.uuidString, forKey: Key.lastDeviceId)
        } else {
            defaults.removeObject(forKey: Key.lastDeviceId)
        }
    }

    public func loadLastConnectedDeviceName() -> String? {
        defaults.string(forKey: Key.lastDeviceName)
    }

    public func saveLastConnectedDeviceName(_ name: String?) {
        if let name {
            defaults.set(name, forKey: Key.lastDeviceName)
        } else {
            defaults.removeObject(forKey: Key.lastDeviceName)
        }
    }
}
