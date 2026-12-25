import Foundation
import Testing
@testable import CorewiseCore

/// The daemon reads config.json as root, so decoding must be forgiving about missing keys
/// and must clamp values that could harm the battery.
@Suite("Config decoding")
struct ConfigTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSON.dec.decode(type, from: Data(json.utf8))
    }

    @Test func emptyConfigUsesDefaults() throws {
        let c = try decode(FanConfig.self, "{}")
        #expect(c == FanConfig())
        #expect(c.mode == .smart)
        #expect(c.fixedPercent == 0.5)
        #expect(!c.boost)
        #expect(c.turbo == .system)
        #expect(c.battery.limitEnabled)
        #expect(c.battery.limit == 80)
        #expect(c.battery.sailing == 5)
        #expect(c.battery.heatProtection)
    }

    @Test func partialConfigKeepsOtherDefaults() throws {
        let c = try decode(FanConfig.self, #"{"mode":"max","battery":{"limit":60}}"#)
        #expect(c.mode == .max)
        #expect(c.battery.limit == 60)
        #expect(c.battery.sailing == 5)
        #expect(c.battery.heatProtection)
    }

    @Test(arguments: [(10, 50), (49, 50), (50, 50), (75, 75), (100, 100), (150, 100)])
    func clampsChargeLimit(_ input: Int, _ expected: Int) throws {
        let b = try decode(BatteryConfig.self, #"{"limit":\#(input)}"#)
        #expect(b.limit == expected)
    }

    @Test(arguments: [(0, 1), (1, 1), (10, 10), (20, 20), (99, 20)])
    func clampsSailingBand(_ input: Int, _ expected: Int) throws {
        let b = try decode(BatteryConfig.self, #"{"sailing":\#(input)}"#)
        #expect(b.sailing == expected)
    }

    @Test func removedTurboOptionReadsAsLeaveAlone() throws {
        // "Turbo off on battery only" was removed; old config files must still load.
        let c = try decode(FanConfig.self, #"{"mode":"silent","turbo":"offOnBattery","battery":{"limit":70}}"#)
        #expect(c.turbo == .system)
        #expect(c.mode == .silent)          // the rest of the config is kept
        #expect(c.battery.limit == 70)
        #expect(TurboMode.allCases == [.system, .on, .off])
    }

    @Test func turboTargets() {
        #expect(TurboMode.system.wantsTurboOff == nil)
        #expect(TurboMode.on.wantsTurboOff == false)
        #expect(TurboMode.off.wantsTurboOff == true)
    }

    @Test func turboStatusFromOlderDaemonStillDecodes() throws {
        // Status written by the old Low Power Mode daemon: unknown keys are ignored.
        let t = try decode(TurboStatus.self, #"{"lowPowerAC":true,"lowPowerBattery":false}"#)
        #expect(t.available == nil && t.limited == nil && t.message == nil)
    }

    @Test func unknownModeIsRejected() {
        // The daemon then keeps its previous config instead of guessing.
        #expect(throws: (any Error).self) { try decode(FanConfig.self, #"{"mode":"turbo-max"}"#) }
    }

    @Test func roundTripsThroughJSON() throws {
        var c = FanConfig()
        c.mode = .fixed
        c.fixedPercent = 0.35
        c.boost = true
        c.turbo = .off
        c.battery.limit = 65
        c.battery.sailing = 3
        c.battery.dischargeToLimit = true
        let back = try JSON.dec.decode(FanConfig.self, from: JSON.enc.encode(c))
        #expect(back == c)
    }

    @Test func customCurveAndAppPathRoundTrip() throws {
        var c = FanConfig()
        c.mode = .custom
        c.custom = CustomCurve(percents: [0.1, 0.2, 0.3, 0.4, 0.5])
        c.appPath = "/Applications/Corewise.app"
        #expect(try JSON.dec.decode(FanConfig.self, from: JSON.enc.encode(c)) == c)
        // A hand-edited file cannot make the curve fall as the CPU heats up.
        let edited = try decode(FanConfig.self, #"{"mode":"custom","custom":{"percents":[1,0,0,0,0]}}"#)
        #expect(edited.custom.percents == [1, 1, 1, 1, 1])
    }

    @Test func untouchedConfigControlsNothing() {
        let c = FanConfig.untouched
        #expect(c.mode == .system && c.turbo == .system && !c.boost)
        #expect(!c.battery.limitEnabled && !c.battery.heatProtection)
        #expect(!c.battery.dischargeToLimit && !c.battery.topUp)
    }

    @Test func everyModeHasTitleAndDetail() {
        for m in FanMode.allCases {
            #expect(!m.title.isEmpty)
            #expect(!m.detail.isEmpty)
        }
        for t in TurboMode.allCases {
            #expect(!t.title.isEmpty)
            #expect(!t.shortTitle.isEmpty)
        }
    }
}

@Suite("App presence")
struct AppPresenceTests {
    private func gone(_ p: inout AppPresence, _ running: Bool, _ installed: Bool, _ now: TimeInterval) -> Bool {
        p.isGone(running: running, installed: installed, now: now)
    }

    @Test func releasesControlOnlyAfterTheGracePeriod() {
        var p = AppPresence()
        #expect(gone(&p, false, false, 100) == false)
        #expect(gone(&p, false, false, 699) == false)
        #expect(gone(&p, false, false, 700) == true)
        // Reinstalling gives control back at once.
        #expect(gone(&p, false, true, 701) == false)
    }

    @Test func anUpdateRestartsTheWait() {
        var p = AppPresence()
        _ = gone(&p, false, false, 0)
        _ = gone(&p, true, false, 500)
        #expect(gone(&p, false, false, 650) == false)
        #expect(gone(&p, false, false, 1250) == true)
    }

    @Test func missingPaths() {
        #expect(!AppPresence.isMissing("/"))
        #expect(AppPresence.isMissing("/no-such-folder/Corewise.app"))
        // An unplugged external disk is not a removed app.
        #expect(!AppPresence.isMissing("/Volumes/no-such-disk/Corewise.app"))
    }
}
