import Foundation
import Testing
@testable import CorewiseCore

@Suite("FanRamp")
struct FanRampTests {
    // 1000–5000 RPM: up to 1000 RPM/s faster, 160 RPM/s slower.
    let lo = 1000.0, hi = 5000.0

    @Test func rampsUpAtMostQuarterRange() {
        #expect(FanRamp.next(current: 1000, demand: 1, min: lo, max: hi) == 2000)
    }

    @Test func rampsDownSlowly() {
        #expect(FanRamp.next(current: 5000, demand: 0, min: lo, max: hi) == 4840)
    }

    @Test func landsExactlyOnTarget() {
        #expect(FanRamp.next(current: 1900, demand: 0.25, min: lo, max: hi) == 2000)
        #expect(FanRamp.next(current: 2100, demand: 0.25, min: lo, max: hi) == 2000)
        #expect(FanRamp.next(current: 2000, demand: 0.25, min: lo, max: hi) == 2000)
    }

    @Test func staysWithinFanLimits() {
        #expect(FanRamp.next(current: 6000, demand: 1, min: lo, max: hi) == 5000)
        #expect(FanRamp.next(current: 500, demand: 0, min: lo, max: hi) == 1000)
        #expect(FanRamp.next(current: 3000, demand: 1.5, min: lo, max: hi) <= hi)
        #expect(FanRamp.next(current: 3000, demand: -1, min: lo, max: hi) >= lo)
    }

    @Test func convergesToFullSpeedInFourSeconds() {
        var rpm = lo
        for _ in 0..<4 { rpm = FanRamp.next(current: rpm, demand: 1, min: lo, max: hi) }
        #expect(rpm == hi)
    }

    @Test func coolsDownGradually() {
        var rpm = hi
        var steps = 0
        while rpm > lo, steps < 100 {
            rpm = FanRamp.next(current: rpm, demand: 0, min: lo, max: hi)
            steps += 1
        }
        #expect(rpm == lo)
        #expect(steps == 25)   // 4000 RPM at 160 RPM/s
    }
}

@Suite("SensorHold")
struct SensorHoldTests {
    @Test func smoothsLikeTempSmoothing() {
        var h = SensorHold()
        #expect(h.update(50) == 50)
        #expect(abs(h.update(60)! - 56) < 1e-9)
    }

    @Test func keepsLastValueThroughShortDropouts() {
        var h = SensorHold()
        _ = h.update(70)
        for _ in 0..<SensorHold.maxMisses {
            #expect(h.update(nil) == 70)   // control stays manual during a brief SMC hiccup
        }
    }

    @Test func givesUpAfterSustainedDropout() {
        var h = SensorHold()
        _ = h.update(70)
        for _ in 0..<SensorHold.maxMisses { _ = h.update(nil) }
        #expect(h.update(nil) == nil)     // hand control back to the system
        #expect(h.update(65) == 65)       // and start fresh once readings return
    }

    @Test func aReadingResetsTheMissCounter() {
        var h = SensorHold()
        _ = h.update(70)
        for _ in 0..<SensorHold.maxMisses { _ = h.update(nil) }
        _ = h.update(70)
        for _ in 0..<SensorHold.maxMisses { #expect(h.update(nil) != nil) }
    }

    @Test func neverHadAValue() {
        var h = SensorHold()
        #expect(h.update(nil) == nil)
        #expect(h.misses == 0)
    }
}

@Suite("TempSmoothing")
struct TempSmoothingTests {
    @Test func passesThroughFirstAndMissingReadings() {
        #expect(TempSmoothing.ema(nil, 55) == 55)
        #expect(TempSmoothing.ema(60, nil) == nil)
        #expect(TempSmoothing.ema(nil, nil) == nil)
    }

    @Test func risesFastFallsSlow() {
        #expect(abs(TempSmoothing.ema(50, 60)! - 56) < 1e-9)
        #expect(abs(TempSmoothing.ema(60, 50)! - 58.5) < 1e-9)
        #expect(TempSmoothing.ema(70, 70) == 70)
    }

    @Test func spikeIsDampedOnTheWayDown() {
        // A 1-second spike from 50 to 90 and back.
        var t = TempSmoothing.ema(50, 90)!   // 74
        t = TempSmoothing.ema(t, 50)!        // 74 - 24 * 0.15 = 70.4
        #expect(abs(t - 70.4) < 1e-9)
    }
}
