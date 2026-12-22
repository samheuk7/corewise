import Foundation
import Testing
@testable import CorewiseCore

/// The daemon no longer rewrites status.json every second: only when what the app shows changes,
/// or as a heartbeat so the app still sees the daemon as running.
@Suite("Status file throttle")
struct StatusThrottleTests {
    private func status(cpu: Double = 60.2, load: Double = 0.31, targets: [Double] = [2000],
                        message: String? = nil) -> DaemonStatus {
        DaemonStatus(timestamp: Date(), mode: .smart, effectiveCurve: "스마트", cpuTemp: cpu, gpuTemp: nil,
                     load: load, demand: 0.2, targets: targets, message: message, battery: nil, turbo: nil)
    }

    @Test func firstStatusIsWritten() {
        var t = StatusThrottle()
        let w1 = t.shouldWrite(status(), now: Date(timeIntervalSince1970: 1000))
        #expect(w1)
    }

    @Test func smallJitterIsSkippedUntilHeartbeat() {
        var t = StatusThrottle()
        let t0 = Date(timeIntervalSince1970: 1000)
        let w2 = t.shouldWrite(status(cpu: 60.2), now: t0)
        #expect(w2)
        let w3 = t.shouldWrite(status(cpu: 60.4, load: 0.32, targets: [2010]), now: t0.addingTimeInterval(1))
        #expect(!w3)
        let w4 = t.shouldWrite(status(cpu: 59.8), now: t0.addingTimeInterval(3))
        #expect(!w4)
        let w5 = t.shouldWrite(status(cpu: 60.1), now: t0.addingTimeInterval(StatusThrottle.heartbeat))
        #expect(w5)
    }

    @Test func visibleChangeIsWrittenRightAway() {
        var t = StatusThrottle()
        let t0 = Date(timeIntervalSince1970: 1000)
        let w6 = t.shouldWrite(status(cpu: 60), now: t0)
        #expect(w6)
        let w7 = t.shouldWrite(status(cpu: 62), now: t0.addingTimeInterval(1))
        #expect(w7)
        let w8 = t.shouldWrite(status(cpu: 62, message: "긴급 냉각"), now: t0.addingTimeInterval(2))
        #expect(w8)
        let w9 = t.shouldWrite(status(cpu: 62, targets: [2400], message: "긴급 냉각"), now: t0.addingTimeInterval(3))
        #expect(w9)
    }

    @Test func heartbeatFitsInsideAliveWindow() {
        // heartbeat + the app's 2 s refresh must stay well inside the window the app uses to call the daemon alive
        #expect(StatusThrottle.heartbeat + 2 < StatusThrottle.aliveWindow)
    }
}
