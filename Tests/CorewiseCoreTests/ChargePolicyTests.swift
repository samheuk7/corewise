import Foundation
import Testing
@testable import CorewiseCore

private func battery(limit: Int = 80, sailing: Int = 5, enabled: Bool = true, heat: Bool = true,
                     discharge: Bool = false, topUp: Bool = false) -> BatteryConfig {
    var c = BatteryConfig()
    c.limitEnabled = enabled
    c.limit = limit
    c.sailing = sailing
    c.heatProtection = heat
    c.dischargeToLimit = discharge
    c.topUp = topUp
    return c
}

private func decide(_ percent: Int, _ cfg: BatteryConfig = battery(), plugged: Bool = true, temp: Double? = 30,
                    wasAllowed: Bool = true, wasHeatPaused: Bool = false, canDischarge: Bool = true) -> ChargeDecision {
    ChargePolicy.decide(percent: percent, pluggedIn: plugged, temperature: temp, config: cfg,
                        chargingAllowed: wasAllowed, heatPaused: wasHeatPaused, canDischarge: canDischarge)
}

@Suite("ChargePolicy — charge limit")
struct ChargeLimitTests {
    @Test func limitOffMeansNormalCharging() {
        let d = decide(95, battery(enabled: false))
        #expect(d.allow)
        #expect(!d.discharge)
        #expect(d.reason == "제한 꺼짐 — 기본 충전")
    }

    @Test func stopsAtLimit() {
        #expect(!decide(80).allow)
        #expect(!decide(99).allow)
        #expect(decide(80).reason == "80% 도달 — 충전 유지(과충전 방지)")
    }

    @Test func resumesBelowSailingBand() {
        let d = decide(75, wasAllowed: false)
        #expect(d.allow)
        #expect(d.reason == "80%까지 충전 중")
    }

    @Test func keepsPreviousStateInsideBand() {
        // 76~79%: no flip-flopping, whatever was applied last stays.
        for p in 76...79 {
            #expect(decide(p, wasAllowed: true).allow, "\(p)% while charging")
            #expect(!decide(p, wasAllowed: false).allow, "\(p)% while holding")
        }
        #expect(decide(77, wasAllowed: false).reason == "75~80% 구간 유지")
    }

    @Test func hysteresisCycle() {
        // Simulate charging up and draining down: charging must switch exactly twice.
        var allowed = true
        var switches = 0
        let path = Array(70...85) + Array((70...84).reversed())
        for p in path {
            let d = decide(p, wasAllowed: allowed)
            if d.allow != allowed { switches += 1 }
            allowed = d.allow
        }
        #expect(switches == 2)
    }

    @Test func topUpChargesToFullOnce() {
        let cfg = battery(topUp: true)
        #expect(decide(90, cfg).allow)
        #expect(decide(90, cfg).reason == "완충 진행 중 (1회)")
        #expect(!decide(100, cfg).allow)
        #expect(decide(100, cfg).reason == "완충 완료")
    }
}

@Suite("ChargePolicy — discharge to limit")
struct DischargeTests {
    @Test func dischargesWhenWellAboveLimit() {
        let d = decide(90, battery(discharge: true))
        #expect(d.discharge)
        #expect(!d.allow)
        #expect(d.reason == "80%까지 방전 중")
    }

    @Test func toleratesTwoPercentOvershoot() {
        #expect(!decide(82, battery(discharge: true)).discharge)
        #expect(decide(83, battery(discharge: true)).discharge)
    }

    @Test func needsAdapterSupportAndNoTopUp() {
        #expect(!decide(90, battery(discharge: true), plugged: false).discharge)
        #expect(!decide(90, battery(discharge: true), canDischarge: false).discharge)
        #expect(!decide(90, battery(discharge: true, topUp: true)).discharge)
        #expect(!decide(90, battery(enabled: false, discharge: true)).discharge)
    }
}

@Suite("ChargePolicy — re-applying SMC keys")
struct ReassertTests {
    private func write(allow: Bool, applied: Bool, charging: Bool = false, first: Bool = false, periodic: Bool = false) -> Bool {
        ChargePolicy.shouldWriteCharging(allow: allow, applied: applied, charging: charging, firstRun: first, periodic: periodic)
    }

    @Test func writesOnChangeAndAtStart() {
        #expect(write(allow: false, applied: true))
        #expect(write(allow: true, applied: false))
        #expect(write(allow: true, applied: true, first: true))
    }

    @Test func reappliesBlockWhenBatteryIsChargingAnyway() {
        // e.g. macOS reset the key after sleep: we think it's blocked but current flows in.
        #expect(write(allow: false, applied: false, charging: true))
    }

    @Test func reappliesBlockPeriodically() {
        #expect(write(allow: false, applied: false, periodic: true))
        #expect(!write(allow: false, applied: false))
    }

    @Test func leavesAllowedChargingAlone() {
        #expect(!write(allow: true, applied: true, charging: true, periodic: true))
    }

    @Test func clearsLeftoverDischargeAtStart() {
        // The key stays on if the daemon died while discharging.
        #expect(ChargePolicy.shouldWriteDischarge(discharge: false, applied: false, firstRun: true, periodic: false))
    }

    @Test func dischargeRewrites() {
        #expect(ChargePolicy.shouldWriteDischarge(discharge: true, applied: false, periodic: false))
        #expect(ChargePolicy.shouldWriteDischarge(discharge: false, applied: true, periodic: false))
        #expect(ChargePolicy.shouldWriteDischarge(discharge: true, applied: true, periodic: true))
        #expect(!ChargePolicy.shouldWriteDischarge(discharge: true, applied: true, periodic: false))
        #expect(!ChargePolicy.shouldWriteDischarge(discharge: false, applied: false, periodic: true))
    }
}

@Suite("ChargePolicy — heat protection")
struct HeatTests {
    @Test func pausesAt40() {
        let d = decide(50, temp: 40)
        #expect(!d.allow)
        #expect(d.heatPaused)
        #expect(d.reason == "배터리 40°C — 고온 충전 일시정지")
    }

    @Test func staysPausedUntil37() {
        #expect(decide(50, temp: 38, wasHeatPaused: true).heatPaused)
        #expect(!decide(50, temp: 38, wasHeatPaused: true).allow)
        #expect(!decide(50, temp: 38, wasHeatPaused: false).heatPaused)
        let cooled = decide(50, temp: 37, wasHeatPaused: true)
        #expect(!cooled.heatPaused)
        #expect(cooled.allow)
    }

    @Test func unknownTemperatureKeepsState() {
        #expect(decide(50, temp: nil, wasHeatPaused: true).heatPaused)
        // …but without a reading it does not block charging on its own.
        #expect(decide(50, temp: nil, wasHeatPaused: true).allow)
    }

    @Test func appliesEvenWithLimitOff() {
        #expect(!decide(50, battery(enabled: false), temp: 41).allow)
    }

    @Test func canBeTurnedOff() {
        let d = decide(50, battery(heat: false), temp: 45)
        #expect(d.allow)
        #expect(!d.heatPaused)
    }

    @Test func limitReasonWinsWhenAlreadyStopped() {
        let d = decide(85, temp: 42)
        #expect(!d.allow)
        #expect(d.heatPaused)
        #expect(d.reason == "80% 도달 — 충전 유지(과충전 방지)")
    }
}

@Suite("ChargePolicy — limit stored in hardware (Intel)")
struct HardwareLimitTests {
    private func hw(_ percent: Int, _ cfg: BatteryConfig = battery(), plugged: Bool = true, charging: Bool = true,
                    temp: Double? = 30, wasHeatPaused: Bool = false, canDischarge: Bool = false) -> HardwareLimitDecision {
        ChargePolicy.decideHardwareLimit(percent: percent, pluggedIn: plugged, charging: charging, temperature: temp,
                                         config: cfg, heatPaused: wasHeatPaused, canDischarge: canDischarge)
    }

    @Test func limitIsStoredBeforeItIsReached() {
        // The daemon can't act while the Mac sleeps, so the limit must already be in place.
        for p in [5, 40, 60, 79, 80, 100] { #expect(hw(p).limit == 80, "\(p)%") }
        #expect(hw(60, plugged: false, charging: false).limit == 80)
    }

    @Test func fullChargeWhenOffOrToppingUp() {
        #expect(hw(90, battery(enabled: false)).limit == 100)
        #expect(hw(90, battery(topUp: true)).limit == 100)
    }

    @Test func heatReallyLowersTheLimit() {
        let d = hw(70, temp: 41)
        #expect(d.heatPaused && !d.allow)
        #expect(d.limit == 50)
        #expect(d.baseLimit == 80)            // what stays when the daemon exits
        #expect(hw(70, temp: 38, wasHeatPaused: true).limit == 50)
        #expect(hw(70, temp: 37, wasHeatPaused: true).limit == 80)
        #expect(hw(70, battery(enabled: false), temp: 41).limit == 50)
        #expect(hw(70, battery(heat: false), temp: 45).limit == 80)
    }

    @Test func saysSoWhenHeatPauseCannotWork() {
        let d = hw(45, temp: 41)
        #expect(d.allow)
        #expect(d.reason == "배터리 41°C — 50% 아래에서는 충전을 멈출 수 없음")
    }

    @Test func reasons() {
        #expect(hw(60).reason == "80%까지 충전 중")
        #expect(hw(78, charging: false).reason == "80% 한도 유지")
        #expect(hw(80).reason == "80% 도달 — 충전 유지(과충전 방지)")
        #expect(hw(90, battery(discharge: true), canDischarge: true).discharge)
        #expect(!hw(90, battery(discharge: true), canDischarge: false).discharge)
    }
}

@Suite("TopUpLatch")
struct TopUpLatchTests {
    private func active(_ l: inout TopUpLatch, _ percent: Int, plugged: Bool = true, full: Bool = false) -> Bool {
        l.isActive(requested: true, percent: percent, pluggedIn: plugged, fullyCharged: full)
    }

    private func requested() -> TopUpLatch {
        var l = TopUpLatch()
        l.configLoaded(requested: false)
        l.configLoaded(requested: true)
        return l
    }

    @Test func endsWhenFullAndStaysEnded() {
        var l = requested()
        #expect(active(&l, 90))
        #expect(!active(&l, 100))
        #expect(!active(&l, 90))              // the app may be closed, so the request is still in the file
    }

    @Test func endsWhenUnplugged() {
        var l = requested()
        #expect(!active(&l, 90, plugged: false))
        #expect(!active(&l, 90))
    }

    @Test func fullFlagCountsOnlyNearTheTop() {
        var l = requested()
        #expect(active(&l, 80, full: true))   // macOS can report "full" at the limit
        #expect(!active(&l, 96, full: true))
    }

    @Test func leftoverRequestAtStartIsIgnoredUntilAskedAgain() {
        var l = TopUpLatch()
        l.configLoaded(requested: true)
        #expect(!active(&l, 60))
        l.configLoaded(requested: false)
        l.configLoaded(requested: true)
        #expect(active(&l, 60))
    }
}
