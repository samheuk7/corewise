import Testing
@testable import CorewiseCore

@Suite("Daemon notice")
struct DaemonNoticeTests {
    private func notice(installed: Bool = true, outdated: Bool = false, blocked: Bool = false,
                        alive: Bool = false, silentFor: Double = 0) -> DaemonNotice {
        DaemonNotice.decide(installed: installed, outdated: outdated, blocked: blocked, alive: alive, silentFor: silentFor)
    }

    @Test func runningDaemonNeedsNothing() {
        #expect(notice(alive: true) == .none)
    }

    @Test func waitsForInstalledDaemonAfterRestart() {
        #expect(notice(silentFor: 0) == .waiting)
        #expect(notice(silentFor: DaemonNotice.gracePeriod - 1) == .waiting)
        #expect(notice(outdated: true, silentFor: 0) == .waiting)
    }

    @Test func suggestsReinstallOnlyAfterLongSilence() {
        #expect(notice(silentFor: DaemonNotice.gracePeriod) == .reinstall)
    }

    @Test func missingDaemonIsReportedRightAway() {
        #expect(notice(installed: false) == .install)
    }

    @Test func blockedDaemonIsReportedEvenWhileRunning() {
        #expect(notice(blocked: true, alive: true) == .blocked)
        #expect(notice(blocked: true, silentFor: 0) == .blocked)
        #expect(notice(blocked: true, silentFor: DaemonNotice.gracePeriod) == .blocked)
        #expect(notice(installed: false, blocked: true) == .install)
    }

    @Test func changedDaemonOffersUpdate() {
        #expect(notice(outdated: true, alive: true) == .update)
    }
}
