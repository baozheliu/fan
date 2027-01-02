import FanBLE
import FanDomain
import Foundation
import Testing

@Suite("FanBLE Protocol, Scheduler & Session Tests")
struct FanBLETests {
    // MARK: - Protocol Codecs

    @Test("FFD1, FFD2, FFD3, FFF7, FFF8, FFC1 binary & ASCII parsing")
    func protocolParsing() throws {
        // FFD1 (real W96D V2.0 38B packet with 0x7FFF invalid temp, 3000mV UVLO, 3673mV no-load base)
        var ffd1 = Data()
        ffd1.append(WITRNProtocol.packUInt16BE(3716)) // voltage mV
        ffd1.append(WITRNProtocol.packUInt16BE(Int(UInt16(bitPattern: Int16(-320))))) // current mA
        ffd1.append(WITRNProtocol.packUInt32BE(17_200)) // capacity mWh
        ffd1.append(WITRNProtocol.packUInt32BE(10_000)) // charged
        ffd1.append(WITRNProtocol.packUInt32BE(4_000)) // discharged
        ffd1.append(WITRNProtocol.packUInt32BE(6_405)) // remaining
        ffd1.append(contentsOf: [0x7F, 0xFF]) // 0x7FFF = temp unavailable sentinel
        ffd1.append(WITRNProtocol.packUInt32BE(1200)) // chg time
        ffd1.append(WITRNProtocol.packUInt32BE(2400)) // dchg time
        ffd1.append(WITRNProtocol.packUInt16BE(3000)) // [30..31] UVLO mV
        ffd1.append(WITRNProtocol.packUInt16BE(3673)) // [32..33] no-load base mV
        ffd1.append(WITRNProtocol.packUInt32BE(0)) // [34..37] delta mWh

        let bat = try WITRNProtocol.parseBatteryInfo(ffd1)
        #expect(bat.voltageMv == 3716)
        #expect(bat.rawCurrentMa == -320)
        #expect(bat.capacityMwh == 17_200)
        #expect(bat.remainingMwh == 6_405)
        #expect(bat.temperatureC == nil)
        #expect(bat.undervoltageMv == 3000)
        #expect(bat.noLoadVoltageMv == 3673)
        #expect(bat.coulombDeltaMwh == 0)
        #expect(bat.rawByteCount == 38)

        // FFD2 with disconnected VBUS sentinel 0x7FFF
        var ffd2 = Data()
        ffd2.append(WITRNProtocol.packUInt32BE(0))
        ffd2.append(contentsOf: [0x7F, 0xFF])
        ffd2.append(contentsOf: [0x01, 0x02, 0x00, 0x01])
        let ps = try WITRNProtocol.parsePowerStatus(ffd2)
        #expect(!ps.vbusConnected)
        #expect(!ps.isEffectivelyConnected)
        #expect(ps.vbusMa == nil)
        #expect(ps.measuredPowerW == nil)
        #expect(ps.chargeState == .discharging)
        #expect(ps.usbCOutputEnabled == true)
        #expect(ps.usbCInputEnabled == false)

        // FFD2 unplugged variant sending 0 mV / 0 mA instead of 0x7FFF
        var ffd2Zero = Data()
        ffd2Zero.append(WITRNProtocol.packUInt32BE(0))
        ffd2Zero.append(WITRNProtocol.packUInt16BE(0))
        ffd2Zero.append(contentsOf: [0x01, 0x02])
        let psZero = try WITRNProtocol.parsePowerStatus(ffd2Zero)
        #expect(!psZero.isEffectivelyConnected)
        #expect(psZero.measuredPowerW == nil)

        // FFD2 charging without independent VBUS current shunt (5.05V, 0 mA)
        var ffd2NoShunt = Data()
        ffd2NoShunt.append(WITRNProtocol.packUInt32BE(5_050))
        ffd2NoShunt.append(WITRNProtocol.packUInt16BE(0))
        ffd2NoShunt.append(contentsOf: [0x01, 0x01])
        let psNoShunt = try WITRNProtocol.parsePowerStatus(ffd2NoShunt)
        #expect(psNoShunt.isEffectivelyConnected)
        #expect(psNoShunt.measuredPowerW == nil)

        // FFD2 charging with real VBUS current sensor (9.0V, 1100 mA -> 9.90 W)
        var ffd2Measured = Data()
        ffd2Measured.append(WITRNProtocol.packUInt32BE(9_000))
        ffd2Measured.append(WITRNProtocol.packUInt16BE(1_100))
        ffd2Measured.append(contentsOf: [0x01, 0x01])
        let psMeasured = try WITRNProtocol.parsePowerStatus(ffd2Measured)
        #expect(psMeasured.isEffectivelyConnected)
        #expect(abs((psMeasured.measuredPowerW ?? 0) - 9.9) < 0.01)

        // FFD3 compat (2B) vs full (5B) with stall bitmask (byte & 0xF7) == 1
        let compatMotor = try WITRNProtocol.parseMotorInfo(Data([0x01, 0x2C]))
        #expect(compatMotor.isCompatMode)
        #expect(compatMotor.currentMa == 300)
        #expect(compatMotor.voltageMv == nil)

        let fullMotor = try WITRNProtocol.parseMotorInfo(Data([0x01, 0x55, 0x09, 0x10, 0xD6])) // 0x09 & 0xF7 == 1 -> blocked
        #expect(!fullMotor.isCompatMode)
        #expect(fullMotor.currentMa == 341)
        #expect(fullMotor.isBlocked == true)
        #expect(fullMotor.voltageMv == 4310)

        // FFF8 1B vs 2B
        #expect(try WITRNProtocol.parseTurboDuration(Data([199])) == (199, 1))
        #expect(try WITRNProtocol.parseTurboDuration(Data([0x01, 0x2C])) == (300, 2))

        // FFC1 BLE_SN
        #expect(try WITRNProtocol.parseBleSn(Data("BLE_SN=1,\0".utf8)) == true)
        #expect(try WITRNProtocol.parseBleSn(Data("BLE_SN=0,".utf8)) == false)
    }

    @Test("FEE0 CRC-8 framing round-trip, XOR encryption, fragmentation, and 500ms timeout reset")
    func feeFramingAndTimeout() throws {
        let verPayload = FeeCommand.buildVersionResponse(version: FirmwareVersion(major: 2, minor: 0))
        let snPayload = FeeCommand.buildSerialNumberResponse(sn: 100_001)

        // Plaintext key = 0 & encrypted key = 0x2A
        let frame1 = try FeeFrameCodec.pack(payload: verPayload, key: 0)
        let frame2 = try FeeFrameCodec.pack(payload: snPayload, key: 0x2A)

        var rx = FeeFrameCodec()
        var decoded: [Data] = []
        // Feed byte-by-byte to verify reassembly across fragmented BLE notifications
        let combined = frame1 + frame2
        for b in combined {
            decoded.append(contentsOf: rx.receive(Data([b])))
        }
        #expect(decoded.count == 2)
        #expect(FeeCommand.parseVersion(from: decoded[0]) == FirmwareVersion(major: 2, minor: 0))
        #expect(FeeCommand.parseSerialNumber(from: decoded[1]) == 100_001)

        // Partial frame timeout (>500ms) must reset state cleanly and decode subsequent valid frame
        let t0 = Date()
        _ = rx.receive(frame1.prefix(3), now: t0)
        let afterTimeout = rx.receive(frame1, now: t0.addingTimeInterval(0.75))
        #expect(afterTimeout.count == 1)
        #expect(FeeCommand.parseVersion(from: afterTimeout[0]) == FirmwareVersion(major: 2, minor: 0))
    }

    // MARK: - Scheduler & Coalescer Reliability

    @Test("GattScheduler prioritizes Write > Read > Poll and fails fast on session invalidation")
    func schedulerPriorityAndFailFast() async throws {
        let scheduler = GattScheduler()
        let order = OrderRecorder()

        // Hold execution slot briefly so queued items accumulate
        let blocker = Task {
            try await scheduler.enqueue(priority: .poll) {
                await order.append("blocker")
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
        try? await Task.sleep(for: .milliseconds(10))

        let pollTask = Task {
            try await scheduler.enqueue(priority: .poll) { await order.append("poll") }
        }
        let readTask = Task {
            try await scheduler.enqueue(priority: .read) { await order.append("read") }
        }
        let writeTask = Task {
            try await scheduler.enqueue(priority: .write) { await order.append("write") }
        }

        _ = try await (blocker.value, pollTask.value, readTask.value, writeTask.value)
        let recorded = await order.items()
        #expect(recorded == ["blocker", "write", "read", "poll"])

        // Now test fail-fast on disconnect/invalidation without deadlock
        let genBefore = await scheduler.currentGeneration
        let hold = Task {
            try await scheduler.enqueue(priority: .poll, expectedGeneration: genBefore) {
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        try? await Task.sleep(for: .milliseconds(10))

        let doomed = Task {
            try await scheduler.enqueue(priority: .write, expectedGeneration: genBefore) { 123 }
        }
        try? await Task.sleep(for: .milliseconds(10))
        await scheduler.invalidateSession(error: FanBLEError.disconnected)

        var threwDisconnected = false
        do {
            _ = try await doomed.value
        } catch let err as FanBLEError {
            threwDisconnected = (err == .disconnected)
        }
        _ = try? await hold.value
        #expect(threwDisconnected)
    }

    @Test("WriteCoalescer collapses 50 rapid slider updates and guarantees final value")
    func writeCoalescerBurst() async throws {
        let sent = IntRecorder()
        let coalescer = WriteCoalescer<Int>(window: .milliseconds(50)) { value in
            await sent.append(value)
            try? await Task.sleep(for: .milliseconds(10))
        }

        for pct in 1...49 {
            try await coalescer.submit(pct, flushImmediately: false)
        }
        try await coalescer.submit(50, flushImmediately: true)

        let values = await sent.items()
        #expect(!values.isEmpty)
        #expect(values.count <= 5)
        #expect(values.last == 50)
    }

    // MARK: - End-to-End MockBLETransport Session Tests

    @Test("FFF7 5-byte Read-Modify-Write preserves V2.0 Eco Mode when updating 4-gear speeds")
    func fff7ReadModifyWritePreservesEcoMode() async throws {
        let mock = MockBLETransport(configuration: .init(simulatedLatency: .zero))
        let client = FanBLEClient(transport: mock, mutexSwitchDelay: .zero, speedCoalesceWindow: .milliseconds(10))

        let device = DiscoveredFanDevice(id: MockBLETransport.defaultVirtualDeviceId, name: "W96D", rssi: -50, isSimulated: true)
        try await client.connect(to: device)

        // Enable Eco Mode (5th byte = 1)
        try await client.setEcoMode(true)
        var raw = await mock.currentSpeedCalibrationRaw()
        #expect(raw.count == 5)
        #expect(raw[4] == 1)

        // Update only the 4 gear speeds (ecoMode: nil) -> 5th byte MUST remain 1!
        try await client.setSpeedCalibration([20, 45, 70, 95], ecoMode: nil)
        raw = await mock.currentSpeedCalibrationRaw()
        #expect(Array(raw) == [20, 45, 70, 95, 1])

        await client.disconnect(userInitiated: true)
    }

    @Test("Client wakes from gear 0, enforces NaturalWind <-> Turbo mutex, and recovers from write retries")
    func mutexAndRetryRecovery() async throws {
        let mock = MockBLETransport(configuration: .init(simulatedLatency: .zero))
        let client = FanBLEClient(transport: mock, mutexSwitchDelay: .zero, speedCoalesceWindow: .milliseconds(10))

        let device = DiscoveredFanDevice(id: MockBLETransport.defaultVirtualDeviceId, name: "W96D", rssi: -50, isSimulated: true)
        try await client.connect(to: device)

        // Power off then set speed -> should automatically send FFF1=1 before FFF3=60
        try await client.setGear(0)
        await mock.clearWriteHistory()
        try await client.setSpeed(60, commitImmediately: true)
        let writesAfterWake = await mock.writeHistory()
        #expect(writesAfterWake.contains { $0.uuid == GATTUUIDs.Characteristic.powerGear && $0.data == Data([0x01]) })
        #expect(writesAfterWake.contains { $0.uuid == GATTUUIDs.Characteristic.fanSpeed && $0.data == Data([60]) })

        // Enable natural wind then enable turbo -> must turn off FFF4 before FFFC=1
        try await client.setNaturalWind(true)
        await mock.clearWriteHistory()
        try await client.setTurbo(true)
        let mutexWrites = await mock.writeHistory()
        let offNatureIdx = mutexWrites.firstIndex { $0.uuid == GATTUUIDs.Characteristic.natureWind && $0.data == Data([0x00]) }
        let onTurboIdx = mutexWrites.firstIndex { $0.uuid == GATTUUIDs.Characteristic.turboMode && $0.data == Data([0x01]) }
        #expect(offNatureIdx != nil)
        #expect(onTurboIdx != nil)
        #expect(offNatureIdx! < onTurboIdx!)

        // Inject 2 transient failures -> 3rd retry succeeds
        await mock.injectWriteFailures(count: 2)
        try await client.setLight(false)

        await client.disconnect(userInitiated: true)
    }

    @Test("FFE3 128-byte curve write verifies readback and blocks MTU truncation")
    func curveWriteVerificationAndMTUCheck() async throws {
        // 1. Valid MTU (512B withResponse) succeeds and verifies all 128 points
        let mockOk = MockBLETransport(configuration: .init(maxWriteLengthWithResponse: 512, simulatedLatency: .zero))
        let clientOk = FanBLEClient(transport: mockOk, mutexSwitchDelay: .zero)
        let dev = DiscoveredFanDevice(id: MockBLETransport.defaultVirtualDeviceId, name: "W96D", rssi: -50, isSimulated: true)
        try await clientOk.connect(to: dev)

        let customCurve = NaturalWindCurve(points: (0..<128).map { ($0 * 100) / 127 }, totalSeconds: 256)
        try await clientOk.writeNaturalWindCurve(customCurve, persistToFlash: true)
        let readBack = try await clientOk.readNaturalWindCurve()
        #expect(readBack.points == customCurve.points)
        await clientOk.disconnect(userInitiated: true)

        // 2. Undersized MTU (< 128B) throws explicit mtuExceeded instead of silently truncating
        let mockSmallMTU = MockBLETransport(
            configuration: .init(maxWriteLengthWithResponse: 20, maxWriteLengthWithoutResponse: 20, simulatedLatency: .zero)
        )
        let clientSmall = FanBLEClient(transport: mockSmallMTU, mutexSwitchDelay: .zero)
        try await clientSmall.connect(to: dev)

        var gotMtuError = false
        do {
            try await clientSmall.writeNaturalWindCurve(customCurve, persistToFlash: false)
        } catch let err as FanBLEError {
            if case .mtuExceeded(let req, let maxSupported) = err {
                gotMtuError = (req == 128 && maxSupported == 20)
            }
        }
        #expect(gotMtuError)
        await clientSmall.disconnect(userInitiated: true)
    }

    @Test("Enabling natural wind wakes motor from gear 0 and polls FFE1/FFF3 live telemetry")
    func naturalWindWakesAndPollsLiveProgress() async throws {
        let mock = MockBLETransport(configuration: .init(simulatedLatency: .zero))
        let client = FanBLEClient(transport: mock, mutexSwitchDelay: .zero)
        let dev = DiscoveredFanDevice(id: MockBLETransport.defaultVirtualDeviceId, name: "W96D", rssi: -50, isSimulated: true)
        try await client.connect(to: dev)

        // Start from gear 0, write an unmistakable curve starting at 92%
        try await client.setGear(0)
        var points = Array(repeating: 15, count: 128)
        points[0] = 92
        points[1] = 88
        try await client.writeNaturalWindCurve(NaturalWindCurve(points: points, totalSeconds: 256), persistToFlash: true)

        await mock.clearWriteHistory()
        try await client.setNaturalWind(true)
        let writes = await mock.writeHistory()
        #expect(writes.contains { $0.uuid == GATTUUIDs.Characteristic.powerGear && $0.data == Data([0x01]) })
        #expect(writes.contains { $0.uuid == GATTUUIDs.Characteristic.natureWind && $0.data == Data([0x01]) })

        // Verify snapshot reflects live natural wind telemetry
        var latest: FanSnapshot?
        for await snap in client.snapshots {
            latest = snap
            break
        }
        #expect(latest?.isNaturalWindOn == true)
        #expect(latest?.speedPercent == 92)
        #expect(latest?.naturalWindRawCount != nil)

        await client.disconnect(userInitiated: true)
    }

    @Test("Connection degrades gracefully when FEE0 service is absent")
    func gracefulDegradationWithoutFeeService() async throws {
        let mockNoFee = MockBLETransport(configuration: .init(includeFeeService: false, simulatedLatency: .zero))
        let client = FanBLEClient(transport: mockNoFee, mutexSwitchDelay: .zero)
        let dev = DiscoveredFanDevice(id: MockBLETransport.defaultVirtualDeviceId, name: "W66D", rssi: -60, isSimulated: true)

        try await client.connect(to: dev)
        // Core speed control must still work smoothly even without FEE0 version/SN
        try await client.setGear(2)
        await client.disconnect(userInitiated: true)
    }
}

private actor OrderRecorder {
    private var values: [String] = []
    func append(_ s: String) { values.append(s) }
    func items() -> [String] { values }
}

private actor IntRecorder {
    private var values: [Int] = []
    func append(_ v: Int) { values.append(v) }
    func items() -> [Int] { values }
}
