import XCTest
@testable import CorewiseCleanup

final class MaintenanceTests: XCTestCase {
    private func state(_ check: SecurityCheck, _ text: String, status: Int32 = 0, timedOut: Bool = false) -> SecurityCheck.State {
        check.state(from: .init(status: status, out: text, err: "", timedOut: timedOut))
    }

    func testSecurityStates() {
        XCTAssertEqual(state(.fileVault, "FileVault is On."), .on)
        XCTAssertEqual(state(.fileVault, "FileVault is Off."), .off)
        XCTAssertEqual(state(.firewall, "Firewall is enabled. (State = 1)"), .on)
        XCTAssertEqual(state(.firewall, "Firewall is blocking all non-essential incoming connections. (State = 2)"), .on)
        XCTAssertEqual(state(.firewall, "Firewall is disabled. (State = 0)"), .off)
        XCTAssertEqual(state(.gatekeeper, "assessments enabled"), .on)
        XCTAssertEqual(state(.gatekeeper, "assessments disabled", status: 1), .off)
        XCTAssertEqual(state(.integrity, "System Integrity Protection status: enabled."), .on)
        XCTAssertEqual(state(.integrity, "System Integrity Protection status: disabled."), .off)
    }

    func testUnexpectedSecurityOutputIsUnknown() {
        for check in SecurityCheck.allCases {
            XCTAssertEqual(state(check, "something else"), .unknown)
            XCTAssertEqual(state(check, "", status: -1), .unknown)
        }
        XCTAssertEqual(state(.fileVault, "FileVault is On.", timedOut: true), .unknown)
    }

    func testParsesOutdatedCasks() throws {
        let json = """
        {"formulae":[{"name":"wget"}],"casks":[
          {"name":"zed","installed_versions":["1.0"],"current_version":"1.1","pinned":true},
          {"name":"iina","installed_versions":"1.3","current_version":"1.4"}]}
        """
        XCTAssertEqual(try BrewUpdates.parse(json), [
            AppUpdate(name: "iina", installed: "1.3", latest: "1.4", pinned: false),
            AppUpdate(name: "zed", installed: "1.0", latest: "1.1", pinned: true),
        ])
        XCTAssertThrowsError(try BrewUpdates.parse("Error"))
        XCTAssertThrowsError(try BrewUpdates.parse(#"{"casks":[{"name":"--force","current_version":"1"}]}"#))
    }

    func testUpgradeArgumentsRejectOptions() throws {
        XCTAssertEqual(try BrewUpdates.upgradeArguments(["iina"]), ["upgrade", "--cask", "--", "iina"])
        XCTAssertThrowsError(try BrewUpdates.upgradeArguments([]))
        XCTAssertThrowsError(try BrewUpdates.upgradeArguments(["-f"]))
        XCTAssertFalse(BrewUpdates.isValidName("a b"))
        XCTAssertFalse(BrewUpdates.isValidName("a\n"))
        XCTAssertTrue(BrewUpdates.isValidName("user/tap/app@beta"))
    }

    func testBrewPathPrefersAppleSilicon() {
        XCTAssertEqual(BrewUpdates.brewPath { _ in true }, "/opt/homebrew/bin/brew")
        XCTAssertNil(BrewUpdates.brewPath { _ in false })
    }

    func testCommandRunnerCollectsOutputAndStatus() async {
        let output = await CommandRunner.run("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"], timeout: 10)
        XCTAssertEqual(output, .init(status: 3, out: "out\n", err: "err\n"))
        let missing = await CommandRunner.run("/no/such/tool", [], timeout: 1)
        XCTAssertEqual(missing.status, -1)
    }

    func testCommandRunnerStopsAfterTimeout() async {
        let start = Date()
        let output = await CommandRunner.run("/bin/sleep", ["30"], timeout: 0.3)
        XCTAssertTrue(output.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testScheduleIsOffByDefault() {
        XCTAssertFalse(CleanSchedule().isDue(Date()))
        XCTAssertEqual(CleanSchedule().action, .notify)
    }

    func testScheduleIsDueAfterInterval() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var schedule = CleanSchedule(enabled: true, days: 7, lastRun: start)
        XCTAssertFalse(schedule.isDue(start.addingTimeInterval(6 * 86_400)))
        XCTAssertTrue(schedule.isDue(start.addingTimeInterval(7 * 86_400)))
        XCTAssertTrue(schedule.isDue(start.addingTimeInterval(-3 * 86_400)))
        schedule.enabled = false
        XCTAssertFalse(schedule.isDue(start.addingTimeInterval(30 * 86_400)))
    }

    func testRunningAppsCachesAreInUse() {
        let running: Set<String> = ["com.example.App"]
        XCTAssertTrue(CleanSchedule.isInUse("com.example.app", running: running))
        XCTAssertTrue(CleanSchedule.isInUse("com.example.App.helper", running: running))
        XCTAssertFalse(CleanSchedule.isInUse("com.example.Apple", running: running))
    }

    func testVendorFoldersOfRunningAppsAreInUse() {
        let running: Set<String> = ["com.google.Chrome", "org.mozilla.firefox"]
        XCTAssertTrue(CleanSchedule.isInUse("Google", running: running))
        XCTAssertTrue(CleanSchedule.isInUse("Firefox", running: running))
        XCTAssertFalse(CleanSchedule.isInUse("Homebrew", running: running))
        XCTAssertFalse(CleanSchedule.isInUse("com", running: running))
    }
}
