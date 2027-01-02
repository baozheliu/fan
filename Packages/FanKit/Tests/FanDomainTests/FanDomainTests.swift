import FanDomain
import Foundation
import Testing

@Suite("FanDomain Core Logic Tests")
struct FanDomainTests {
    @Test("FirmwareVersion semantic comparison and marker byte parsing")
    func firmwareVersionParsingAndComparison() {
        let v13 = FirmwareVersion(markerByte: 13)
        let v20 = FirmwareVersion(markerByte: 20)
        #expect(v13 == FirmwareVersion(major: 1, minor: 3))
        #expect(v20 == FirmwareVersion(major: 2, minor: 0))
        #expect(v20?.displayTag == "V2.0")
        #expect(FirmwareVersion(markerByte: 0) == nil)

        let v19 = FirmwareVersion(string: "1.9")!
        let v110 = FirmwareVersion(string: "1.10")!
        #expect(v19 < v110)
    }

    @Test("FirmwareFeatureGate evolves accurately across V1.3, V1.5, V1.6, V1.7, V1.9, V2.0")
    func firmwareFeatureGating() {
        let f13 = FirmwareFeatureGate.enabledFeatures(for: FirmwareVersion(major: 1, minor: 3))
        #expect(f13.contains(.turbo))
        #expect(f13.contains(.bleName))
        #expect(!f13.contains(.turbo2Byte))
        #expect(!f13.contains(.nightMode))

        let f15 = FirmwareFeatureGate.enabledFeatures(for: FirmwareVersion(major: 1, minor: 5))
        #expect(f15.contains(.turbo2Byte))
        #expect(f15.contains(.turboCountdown))
        #expect(!f15.contains(.bleName))

        let f20 = FirmwareFeatureGate.enabledFeatures(for: FirmwareVersion(major: 2, minor: 0))
        #expect(f20.contains(.nightMode))
        #expect(f20.contains(.bleSn))
        #expect(f20.contains(.ecoMode))
        #expect(f20.contains(.softwareCoulombCounter))
    }

    @Test("CurveGenerator produces 128 points respecting clip and scale bounds")
    func curveGeneratorBounds() {
        var clipCfg = WindCurvePresetStyle.strong.defaultConfig
        clipCfg.lowerBound = 20
        clipCfg.upperBound = 80
        clipCfg.boundsMode = .clip

        let clipped = CurveGenerator.generate(config: clipCfg, seed: 42)
        #expect(clipped.points.count == 128)
        #expect(clipped.points.allSatisfy { (20...80).contains($0) })

        var scaleCfg = clipCfg
        scaleCfg.boundsMode = .scale
        let scaled = CurveGenerator.generate(config: scaleCfg, seed: 42)
        #expect(scaled.points.count == 128)
        #expect(scaled.points.min() == 20)
        #expect(scaled.points.max() == 80)
    }

    @Test("Freehand stroke interpolation fills gaps smoothly in both directions")
    func freehandStrokeInterpolation() {
        var points = Array(repeating: 0, count: 128)
        CurveGenerator.interpolateStroke(in: &points, fromIndex: 10, fromValue: 20, toIndex: 14, toValue: 60)
        #expect(points[10] == 20)
        #expect(points[11] == 30)
        #expect(points[12] == 40)
        #expect(points[13] == 50)
        #expect(points[14] == 60)

        // Reverse direction drag
        CurveGenerator.interpolateStroke(in: &points, fromIndex: 20, fromValue: 80, toIndex: 16, toValue: 40)
        #expect(points[16] == 40)
        #expect(points[18] == 60)
        #expect(points[20] == 80)
    }

    @Test("Validation enforces shutdown delay floor, non-decreasing calibration, and mWh conversion")
    func validationRules() throws {
        #expect(try FanValidation.normalizeShutdownDelay(0) == 0)
        #expect(try FanValidation.normalizeShutdownDelay(5) == 10)
        #expect(try FanValidation.normalizeShutdownDelay(300) == 300)

        #expect(throws: FanBLEError.self) {
            _ = try FanValidation.validateSpeedCalibration([40, 30, 60, 100])
        }
        #expect(try FanValidation.validateSpeedCalibration([25, 40, 60, 100]) == [25, 40, 60, 100])
        #expect(try FanValidation.calculateCapacityMwh(mah: 4778, nominalVoltageV: 3.6) == 17_201)
    }

    @Test("BatteryEstimator computes SOC and discharge runtime accurately")
    func batteryEstimation() {
        #expect(BatteryEstimator.estimatePercent(voltageMv: 2900) == 0)
        #expect(BatteryEstimator.estimatePercent(voltageMv: 4200) == 100)
        let mid = BatteryEstimator.estimatePercent(voltageMv: 3710)
        #expect(mid > 40 && mid < 55)

        // 10000 mWh remaining at 4.0V * 500mA = 2000mW -> 5 hours = 300 minutes
        let mins = BatteryEstimator.estimatedRuntimeMinutes(remainingMwh: 10_000, voltageMv: 4000, dischargeCurrentMa: 500)
        #expect(mins == 300)
        // Below 10mA idle -> nil
        #expect(BatteryEstimator.estimatedRuntimeMinutes(remainingMwh: 10_000, voltageMv: 4000, dischargeCurrentMa: 5) == nil)
    }

    @Test("NaturalWindPhaseTracker phase-locks mid-curve from consecutive real FFF3 speed readings")
    func naturalWindPhaseLocking() {
        // Real captured W96D curve segment around indices 19..30
        var curve = Array(repeating: 1, count: 128)
        curve[19] = 34 // 0x22
        curve[20] = 35 // 0x23
        curve[21] = 36 // 0x24
        curve[27] = 93 // 0x5D
        curve[28] = 68 // 0x44
        curve[29] = 53 // 0x35
        curve[30] = 46 // 0x2E

        var tracker = NaturalWindPhaseTracker()
        let t0 = Date()
        _ = tracker.observe(measuredSpeed: 34, in: curve, totalSeconds: 256, at: t0)
        _ = tracker.observe(measuredSpeed: 35, in: curve, totalSeconds: 256, at: t0.addingTimeInterval(2))
        let locked21 = tracker.observe(measuredSpeed: 36, in: curve, totalSeconds: 256, at: t0.addingTimeInterval(4))
        #expect(locked21 == 21)

        // Track forward through step jump 93 -> 68 -> 53
        let locked27 = tracker.observe(measuredSpeed: 93, in: curve, totalSeconds: 256, at: t0.addingTimeInterval(16))
        #expect(locked27 == 27)
        let locked28 = tracker.observe(measuredSpeed: 68, in: curve, totalSeconds: 256, at: t0.addingTimeInterval(18))
        #expect(locked28 == 28)
    }

    @Test("FanSnapshot.matchedActiveGear prevents gear strip misalignment with real motor speed")
    func matchedActiveGearConsistency() {
        // Off state
        let off = FanSnapshot(gear: 0, speedPercent: 0, speedCalibration: [25, 40, 60, 100])
        #expect(off.matchedActiveGear == 0)

        // Exact gear 4 match
        let gear4 = FanSnapshot(gear: 4, speedPercent: 85, speedCalibration: [25, 40, 60, 85])
        #expect(gear4.matchedActiveGear == 4)

        // Stale gear 1 while motor was moved to 85% (matches gear 4 -> resolves to 4, never stale 1)
        let staleGear1At85 = FanSnapshot(gear: 1, speedPercent: 85, speedCalibration: [25, 40, 60, 85])
        #expect(staleGear1At85.matchedActiveGear == 4)

        // Custom stepless speed 73% between gear 3 (60%) and gear 4 (85%) -> highlights no gear
        let customStepless = FanSnapshot(gear: 1, speedPercent: 73, speedCalibration: [25, 40, 60, 85])
        #expect(customStepless.matchedActiveGear == nil)

        // Duplicate calibrated speeds (domino push) preserve exact active gear
        let duplicate = FanSnapshot(gear: 3, speedPercent: 60, speedCalibration: [25, 60, 60, 100])
        #expect(duplicate.matchedActiveGear == 3)

        // Natural wind & Turbo suppress gear highlight
        let natural = FanSnapshot(gear: 1, speedPercent: 25, isNaturalWindOn: true, speedCalibration: [25, 40, 60, 100])
        #expect(natural.matchedActiveGear == nil)
        let turbo = FanSnapshot(gear: 4, speedPercent: 100, isTurboOn: true, speedCalibration: [25, 40, 60, 100])
        #expect(turbo.matchedActiveGear == nil)
    }
}
