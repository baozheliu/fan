@preconcurrency import CoreBluetooth
import FanDomain
import Foundation

/// Production `BLETransport` backed by Apple's `CoreBluetooth`.
///
/// Concurrency safety contract:
/// - All `CBCentralManager`, `CBPeripheral`, and `PendingOperationRegistry` mutations execute strictly on `cbQueue`.
/// - Every `CheckedContinuation` is registered with a timeout work item and atomically drained on disconnect / power-off,
///   guaranteeing single-resume semantics and zero deadlocks.
public final class CoreBluetoothTransport: NSObject, BLETransport, @unchecked Sendable {
    public let isSimulated = false

    private let cbQueue = DispatchQueue(label: "com.fancontrol.ble.central", qos: .userInitiated)
    private var centralManager: CBCentralManager!

    private var adapterState: BluetoothAdapterState = .unknown
    private var discoveredPeripherals: [UUID: (peripheral: CBPeripheral, device: DiscoveredFanDevice)] = [:]
    private var lastScanYieldTime: CFAbsoluteTime = 0
    private var pendingScanYieldItem: DispatchWorkItem?
    private var connectedPeripheral: CBPeripheral?
    private var characteristics: [String: CBCharacteristic] = [:]

    // Streams
    private let adapterStreamPair: (stream: AsyncStream<BluetoothAdapterState>, cont: AsyncStream<BluetoothAdapterState>.Continuation)
    private let devicesStreamPair: (stream: AsyncStream<[DiscoveredFanDevice]>, cont: AsyncStream<[DiscoveredFanDevice]>.Continuation)
    private let disconnectStreamPair: (stream: AsyncStream<UUID>, cont: AsyncStream<UUID>.Continuation)
    private var notifyContinuations: [String: [UUID: AsyncStream<Data>.Continuation]] = [:]

    // Pending operation registry (all accessed strictly on `cbQueue`)
    private struct PendingBox<T: Sendable> {
        let id = UUID()
        var continuation: CheckedContinuation<T, Error>?
        var timeoutItem: DispatchWorkItem?

        mutating func succeed(_ value: T) {
            timeoutItem?.cancel()
            timeoutItem = nil
            let cont = continuation
            continuation = nil
            cont?.resume(returning: value)
        }

        mutating func fail(_ error: Error) {
            timeoutItem?.cancel()
            timeoutItem = nil
            let cont = continuation
            continuation = nil
            cont?.resume(throwing: error)
        }
    }

    private var pendingConnect: PendingBox<DiscoveredFanDevice>?
    private var pendingDiscover: PendingBox<[GATTCharacteristicDescriptor]>?
    private var pendingServiceDiscoveryCount = 0
    private var pendingReads: [String: [PendingBox<Data>]] = [:]
    private var pendingWrites: [String: [PendingBox<Void>]] = [:]
    private var pendingNotifies: [String: [PendingBox<Void>]] = [:]

    public var adapterStateStream: AsyncStream<BluetoothAdapterState> { adapterStreamPair.stream }
    public var discoveredDevicesStream: AsyncStream<[DiscoveredFanDevice]> { devicesStreamPair.stream }
    public var disconnectEventsStream: AsyncStream<UUID> { disconnectStreamPair.stream }

    public override init() {
        var adapterCont: AsyncStream<BluetoothAdapterState>.Continuation!
        let adapterStream = AsyncStream<BluetoothAdapterState> { adapterCont = $0 }
        self.adapterStreamPair = (adapterStream, adapterCont)

        var devicesCont: AsyncStream<[DiscoveredFanDevice]>.Continuation!
        let devicesStream = AsyncStream<[DiscoveredFanDevice]> { devicesCont = $0 }
        self.devicesStreamPair = (devicesStream, devicesCont)

        var disconnectCont: AsyncStream<UUID>.Continuation!
        let disconnectStream = AsyncStream<UUID> { disconnectCont = $0 }
        self.disconnectStreamPair = (disconnectStream, disconnectCont)

        super.init()
        self.centralManager = CBCentralManager(delegate: self, queue: cbQueue, options: [
            CBCentralManagerOptionShowPowerAlertKey: true,
        ])
    }

    // MARK: - BLETransport

    public func currentAdapterState() async -> BluetoothAdapterState {
        await withCheckedContinuation { cont in
            cbQueue.async {
                cont.resume(returning: self.adapterState)
            }
        }
    }

    public func startScan(serviceUUIDs: [String]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            cbQueue.async {
                guard self.adapterState == .poweredOn else {
                    cont.resume(throwing: FanBLEError.bluetoothUnavailable(self.adapterState.statusMessage))
                    return
                }
                self.discoveredPeripherals.removeAll()
                self.devicesStreamPair.cont.yield([])
                let cbUUIDs = serviceUUIDs.map { CBUUID(string: $0) }
                self.centralManager.scanForPeripherals(
                    withServices: cbUUIDs.isEmpty ? nil : cbUUIDs,
                    options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
                )
                cont.resume()
            }
        }
    }

    public func stopScan() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            cbQueue.async {
                self.pendingScanYieldItem?.cancel()
                self.pendingScanYieldItem = nil
                if self.centralManager.isScanning {
                    self.centralManager.stopScan()
                }
                cont.resume()
            }
        }
    }

    public func connect(deviceId: UUID, timeout: Duration) async throws -> DiscoveredFanDevice {
        try await withCheckedThrowingContinuation { cont in
            cbQueue.async {
                guard self.adapterState == .poweredOn else {
                    cont.resume(throwing: FanBLEError.bluetoothUnavailable(self.adapterState.statusMessage))
                    return
                }

                let peripheral: CBPeripheral
                if let cached = self.discoveredPeripherals[deviceId]?.peripheral {
                    peripheral = cached
                } else if let retrieved = self.centralManager.retrievePeripherals(withIdentifiers: [deviceId]).first {
                    peripheral = retrieved
                    let dev = DiscoveredFanDevice(id: deviceId, name: retrieved.name ?? "WITRN Fan", rssi: -60)
                    self.discoveredPeripherals[deviceId] = (retrieved, dev)
                } else {
                    cont.resume(throwing: FanBLEError.deviceNotFound)
                    return
                }

                if self.centralManager.isScanning {
                    self.centralManager.stopScan()
                }

                self.failAllPending(with: FanBLEError.cancelled)
                self.characteristics.removeAll()

                var box = PendingBox(continuation: cont)
                let item = DispatchWorkItem { [weak weakSelf = self] in
                    guard let self = weakSelf else { return }
                    self.centralManager.cancelPeripheralConnection(peripheral)
                    self.pendingConnect?.fail(FanBLEError.timeout("连接设备"))
                    self.pendingConnect = nil
                }
                box.timeoutItem = item
                self.pendingConnect = box
                self.cbQueue.asyncAfter(deadline: .now() + timeout.timeInterval, execute: item)

                peripheral.delegate = self
                self.centralManager.connect(peripheral, options: nil)
            }
        }
    }

    public func disconnect() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            cbQueue.async {
                let peripheral = self.connectedPeripheral
                self.connectedPeripheral = nil
                self.characteristics.removeAll()
                self.failAllPending(with: FanBLEError.disconnected)
                if let peripheral {
                    self.centralManager.cancelPeripheralConnection(peripheral)
                }
                cont.resume()
            }
        }
    }

    public func discoverCharacteristics(serviceUUIDs: [String]) async throws -> [GATTCharacteristicDescriptor] {
        try await withCheckedThrowingContinuation { cont in
            cbQueue.async {
                guard let peripheral = self.connectedPeripheral else {
                    cont.resume(throwing: FanBLEError.notConnected)
                    return
                }
                self.characteristics.removeAll()
                var box = PendingBox(continuation: cont)
                let item = DispatchWorkItem { [weak weakSelf = self] in
                    guard let self = weakSelf else { return }
                    self.pendingDiscover?.fail(FanBLEError.timeout("发现 GATT 服务与特征"))
                    self.pendingDiscover = nil
                }
                box.timeoutItem = item
                self.pendingDiscover = box
                self.pendingServiceDiscoveryCount = 0
                self.cbQueue.asyncAfter(deadline: .now() + 8.0, execute: item)

                let cbServices = serviceUUIDs.isEmpty ? nil : serviceUUIDs.map { CBUUID(string: $0) }
                peripheral.discoverServices(cbServices)
            }
        }
    }

    public func readValue(characteristicUUID: String, timeout: Duration) async throws -> Data {
        let key = characteristicUUID.uppercased()
        return try await withCheckedThrowingContinuation { cont in
            cbQueue.async {
                guard let peripheral = self.connectedPeripheral else {
                    cont.resume(throwing: FanBLEError.notConnected)
                    return
                }
                guard let char = self.characteristics[key] else {
                    cont.resume(throwing: FanBLEError.characteristicMissing(GATTUUIDs.shortLabel(for: key)))
                    return
                }
                var box = PendingBox(continuation: cont)
                let boxId = box.id
                let item = DispatchWorkItem { [weak weakSelf = self] in
                    weakSelf?.failPendingRead(key: key, id: boxId, error: FanBLEError.timeout("读取 \(GATTUUIDs.shortLabel(for: key))"))
                }
                box.timeoutItem = item
                self.pendingReads[key, default: []].append(box)
                self.cbQueue.asyncAfter(deadline: .now() + timeout.timeInterval, execute: item)
                peripheral.readValue(for: char)
            }
        }
    }

    public func writeValue(
        characteristicUUID: String,
        data: Data,
        withResponse: Bool,
        timeout: Duration
    ) async throws {
        let key = characteristicUUID.uppercased()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            cbQueue.async {
                guard let peripheral = self.connectedPeripheral else {
                    cont.resume(throwing: FanBLEError.notConnected)
                    return
                }
                guard let char = self.characteristics[key] else {
                    cont.resume(throwing: FanBLEError.characteristicMissing(GATTUUIDs.shortLabel(for: key)))
                    return
                }
                // Auto-align write type with actual peripheral characteristic properties
                let effectiveWithResponse: Bool
                if withResponse {
                    if char.properties.contains(.write) {
                        effectiveWithResponse = true
                    } else if char.properties.contains(.writeWithoutResponse) {
                        effectiveWithResponse = false
                    } else {
                        cont.resume(throwing: FanBLEError.operationUnsupported("特征 \(GATTUUIDs.shortLabel(for: key)) 不支持写入"))
                        return
                    }
                } else {
                    if char.properties.contains(.writeWithoutResponse) {
                        effectiveWithResponse = false
                    } else if char.properties.contains(.write) {
                        effectiveWithResponse = true
                    } else {
                        cont.resume(throwing: FanBLEError.operationUnsupported("特征 \(GATTUUIDs.shortLabel(for: key)) 不支持写入"))
                        return
                    }
                }

                let writeType: CBCharacteristicWriteType = effectiveWithResponse ? .withResponse : .withoutResponse
                if !effectiveWithResponse {
                    let maxLen = peripheral.maximumWriteValueLength(for: .withoutResponse)
                    if data.count > maxLen {
                        cont.resume(throwing: FanBLEError.mtuExceeded(required: data.count, maxSupported: maxLen))
                        return
                    }
                    peripheral.writeValue(data, for: char, type: .withoutResponse)
                    cont.resume()
                    return
                }

                var box = PendingBox<Void>(continuation: cont)
                let boxId = box.id
                let item = DispatchWorkItem { [weak weakSelf = self] in
                    weakSelf?.failPendingWrite(key: key, id: boxId, error: FanBLEError.timeout("写入 \(GATTUUIDs.shortLabel(for: key))"))
                }
                box.timeoutItem = item
                self.pendingWrites[key, default: []].append(box)
                self.cbQueue.asyncAfter(deadline: .now() + timeout.timeInterval, execute: item)
                peripheral.writeValue(data, for: char, type: writeType)
            }
        }
    }

    public func setNotify(characteristicUUID: String, enabled: Bool, timeout: Duration) async throws {
        let key = characteristicUUID.uppercased()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            cbQueue.async {
                guard let peripheral = self.connectedPeripheral else {
                    cont.resume(throwing: FanBLEError.notConnected)
                    return
                }
                guard let char = self.characteristics[key] else {
                    cont.resume(throwing: FanBLEError.characteristicMissing(GATTUUIDs.shortLabel(for: key)))
                    return
                }
                if char.isNotifying == enabled {
                    cont.resume()
                    return
                }
                var box = PendingBox<Void>(continuation: cont)
                let boxId = box.id
                let item = DispatchWorkItem { [weak weakSelf = self] in
                    weakSelf?.failPendingNotify(key: key, id: boxId, error: FanBLEError.timeout("订阅 \(GATTUUIDs.shortLabel(for: key))"))
                }
                box.timeoutItem = item
                self.pendingNotifies[key, default: []].append(box)
                self.cbQueue.asyncAfter(deadline: .now() + timeout.timeInterval, execute: item)
                peripheral.setNotifyValue(enabled, for: char)
            }
        }
    }

    public func notificationStream(characteristicUUID: String) async -> AsyncStream<Data> {
        let key = characteristicUUID.uppercased()
        let token = UUID()
        return AsyncStream { cont in
            cbQueue.async {
                self.notifyContinuations[key, default: [:]][token] = cont
            }
            cont.onTermination = { [weak weakSelf = self] _ in
                guard let strongSelf = weakSelf else { return }
                strongSelf.cbQueue.async {
                    strongSelf.notifyContinuations[key]?.removeValue(forKey: token)
                }
            }
        }
    }

    public func maximumWriteLength(withResponse: Bool) async -> Int {
        await withCheckedContinuation { cont in
            cbQueue.async {
                guard let peripheral = self.connectedPeripheral else {
                    cont.resume(returning: 20)
                    return
                }
                let maxLen = peripheral.maximumWriteValueLength(for: withResponse ? .withResponse : .withoutResponse)
                cont.resume(returning: maxLen)
            }
        }
    }

    // MARK: - Pending Registry Cleanup (always on `cbQueue`)

    private func failAllPending(with error: Error) {
        pendingConnect?.fail(error)
        pendingConnect = nil

        pendingDiscover?.fail(error)
        pendingDiscover = nil

        for key in Array(pendingReads.keys) {
            if var list = pendingReads.removeValue(forKey: key) {
                for i in list.indices { list[i].fail(error) }
            }
        }
        for key in Array(pendingWrites.keys) {
            if var list = pendingWrites.removeValue(forKey: key) {
                for i in list.indices { list[i].fail(error) }
            }
        }
        for key in Array(pendingNotifies.keys) {
            if var list = pendingNotifies.removeValue(forKey: key) {
                for i in list.indices { list[i].fail(error) }
            }
        }
    }

    private func failPendingRead(key: String, id: UUID, error: Error) {
        guard var list = pendingReads[key], let idx = list.firstIndex(where: { $0.id == id }) else { return }
        var box = list.remove(at: idx)
        pendingReads[key] = list.isEmpty ? nil : list
        box.fail(error)
    }

    private func failPendingWrite(key: String, id: UUID, error: Error) {
        guard var list = pendingWrites[key], let idx = list.firstIndex(where: { $0.id == id }) else { return }
        var box = list.remove(at: idx)
        pendingWrites[key] = list.isEmpty ? nil : list
        box.fail(error)
    }

    private func failPendingNotify(key: String, id: UUID, error: Error) {
        guard var list = pendingNotifies[key], let idx = list.firstIndex(where: { $0.id == id }) else { return }
        var box = list.remove(at: idx)
        pendingNotifies[key] = list.isEmpty ? nil : list
        box.fail(error)
    }

    private func mapAdapterState(_ state: CBManagerState) -> BluetoothAdapterState {
        switch state {
        case .unknown: .unknown
        case .resetting: .resetting
        case .unsupported: .unsupported
        case .unauthorized: .unauthorized
        case .poweredOff: .poweredOff
        case .poweredOn: .poweredOn
        @unknown default: .unknown
        }
    }

    private func mapProperties(_ props: CBCharacteristicProperties) -> GATTCharacteristicProperties {
        var result: GATTCharacteristicProperties = []
        if props.contains(.read) { result.insert(.read) }
        if props.contains(.write) { result.insert(.write) }
        if props.contains(.writeWithoutResponse) { result.insert(.writeWithoutResponse) }
        if props.contains(.notify) { result.insert(.notify) }
        if props.contains(.indicate) { result.insert(.indicate) }
        return result
    }

    private func normalizedUUID(_ uuid: CBUUID) -> String {
        let s = uuid.uuidString.uppercased()
        if s.count == 4 {
            return GATTUUIDs.full128(s)
        }
        return s
    }
}

// MARK: - CBCentralManagerDelegate

extension CoreBluetoothTransport: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let mapped = mapAdapterState(central.state)
        adapterState = mapped
        adapterStreamPair.cont.yield(mapped)
        if mapped != .poweredOn {
            connectedPeripheral = nil
            characteristics.removeAll()
            failAllPending(with: FanBLEError.bluetoothUnavailable(mapped.statusMessage))
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = (advName?.isEmpty == false ? advName : nil) ?? peripheral.name ?? "WITRN Fan"
        let rssiValue = RSSI.intValue == 127 ? -99 : RSSI.intValue
        let isNewDevice = discoveredPeripherals[peripheral.identifier] == nil
        let device = DiscoveredFanDevice(id: peripheral.identifier, name: name, rssi: rssiValue)
        discoveredPeripherals[peripheral.identifier] = (peripheral, device)

        let now = CFAbsoluteTimeGetCurrent()
        // Emit immediately for brand-new devices; throttle RSSI-only updates to 350ms to prevent main-thread flooding.
        if isNewDevice || (now - lastScanYieldTime) >= 0.35 {
            pendingScanYieldItem?.cancel()
            pendingScanYieldItem = nil
            lastScanYieldTime = now
            let sorted = discoveredPeripherals.values
                .map(\.device)
                .sorted { $0.rssi > $1.rssi }
            devicesStreamPair.cont.yield(sorted)
        } else if pendingScanYieldItem == nil {
            let item = DispatchWorkItem { [weak weakSelf = self] in
                guard let strongSelf = weakSelf else { return }
                strongSelf.pendingScanYieldItem = nil
                strongSelf.lastScanYieldTime = CFAbsoluteTimeGetCurrent()
                let sorted = strongSelf.discoveredPeripherals.values
                    .map(\.device)
                    .sorted { $0.rssi > $1.rssi }
                strongSelf.devicesStreamPair.cont.yield(sorted)
            }
            pendingScanYieldItem = item
            cbQueue.asyncAfter(deadline: .now() + 0.35, execute: item)
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedPeripheral = peripheral
        let dev = discoveredPeripherals[peripheral.identifier]?.device
            ?? DiscoveredFanDevice(id: peripheral.identifier, name: peripheral.name ?? "WITRN Fan", rssi: -60)
        pendingConnect?.succeed(dev)
        pendingConnect = nil
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let err = error.map { FanBLEError.protocolError($0.localizedDescription) } ?? FanBLEError.disconnected
        pendingConnect?.fail(err)
        pendingConnect = nil
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let wasConnected = connectedPeripheral?.identifier == peripheral.identifier
        connectedPeripheral = nil
        characteristics.removeAll()
        failAllPending(with: FanBLEError.disconnected)
        if wasConnected {
            disconnectStreamPair.cont.yield(peripheral.identifier)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension CoreBluetoothTransport: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            pendingDiscover?.fail(FanBLEError.protocolError(error.localizedDescription))
            pendingDiscover = nil
            return
        }
        let services = peripheral.services ?? []
        if services.isEmpty {
            pendingDiscover?.succeed([])
            pendingDiscover = nil
            return
        }
        pendingServiceDiscoveryCount = services.count
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let chars = service.characteristics {
            for char in chars {
                characteristics[normalizedUUID(char.uuid)] = char
            }
        }
        pendingServiceDiscoveryCount = max(0, pendingServiceDiscoveryCount - 1)
        if pendingServiceDiscoveryCount == 0 {
            let descriptors: [GATTCharacteristicDescriptor] = characteristics.values.compactMap { char in
                guard let serviceUUID = char.service?.uuid else { return nil }
                return GATTCharacteristicDescriptor(
                    serviceUUID: normalizedUUID(serviceUUID),
                    uuid: normalizedUUID(char.uuid),
                    properties: mapProperties(char.properties)
                )
            }
            pendingDiscover?.succeed(descriptors)
            pendingDiscover = nil
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let key = normalizedUUID(characteristic.uuid)
        if var list = pendingReads[key], !list.isEmpty {
            var box = list.removeFirst()
            pendingReads[key] = list.isEmpty ? nil : list
            if let error {
                box.fail(FanBLEError.protocolError(error.localizedDescription))
            } else {
                box.succeed(characteristic.value ?? Data())
            }
            return
        }

        if error == nil, let data = characteristic.value, let subscribers = notifyContinuations[key] {
            for cont in subscribers.values {
                cont.yield(data)
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        let key = normalizedUUID(characteristic.uuid)
        guard var list = pendingWrites[key], !list.isEmpty else { return }
        var box = list.removeFirst()
        pendingWrites[key] = list.isEmpty ? nil : list
        if let error {
            box.fail(FanBLEError.protocolError(error.localizedDescription))
        } else {
            box.succeed(())
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let key = normalizedUUID(characteristic.uuid)
        guard var list = pendingNotifies[key], !list.isEmpty else { return }
        var box = list.removeFirst()
        pendingNotifies[key] = list.isEmpty ? nil : list
        if let error {
            box.fail(FanBLEError.protocolError(error.localizedDescription))
        } else {
            box.succeed(())
        }
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let c = components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }
}
