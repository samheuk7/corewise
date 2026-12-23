import XCTest
@testable import CorewiseInternet

final class IncidentTrackerTests: XCTestCase {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    let bad = Diagnosis.beyondRouter
    let ok = Diagnosis.normal

    func at(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }

    func run(_ steps: [(TimeInterval, Diagnosis)]) -> [IncidentEvent?] {
        var tracker = IncidentTracker()
        var events: [IncidentEvent?] = []
        for (seconds, diagnosis) in steps {
            events.append(tracker.ingest(diagnosis, at: at(seconds)))
        }
        return events
    }

    func testTwoFailuresAreIgnored() {
        let events = run([(0, bad), (10, bad), (20, ok)])
        XCTAssertTrue(events.allSatisfy { $0 == nil })
    }

    func testStartIsBackdated() {
        let events = run([(0, bad), (10, bad), (20, bad)])
        guard case .started(let incident)? = events[2] else { return XCTFail("시작 이벤트 없음") }
        XCTAssertEqual(incident.start, at(0))
        XCTAssertTrue(incident.isOpen)
    }

    func testRecovery() {
        let events = run([(0, bad), (10, bad), (20, bad), (30, ok), (40, ok)])
        guard case .recovered(let incident)? = events[4] else { return XCTFail("복구 이벤트 없음") }
        XCTAssertEqual(incident.end, at(30))
        XCTAssertEqual(incident.duration, 30)
        XCTAssertFalse(incident.isOpen)
    }

    func testSingleSuccessDoesNotRecover() {
        let events = run([(0, bad), (10, bad), (20, bad), (30, ok), (40, bad)])
        XCTAssertNil(events[3])
        guard case .updated(let incident)? = events[4] else { return XCTFail("장애가 닫힘") }
        XCTAssertTrue(incident.isOpen)
    }

    func testCauseIsMostFrequent() {
        let events = run([(0, .router), (10, bad), (20, bad)])
        guard case .started(let incident)? = events[2] else { return XCTFail("시작 이벤트 없음") }
        XCTAssertEqual(incident.cause, .beyondRouter)
    }

    func testSleepIsExcluded() {
        let events = run([(0, bad), (10, bad), (20, bad),
                          (3620, bad), (3630, bad), (3640, ok), (3650, ok)])
        guard case .recovered(let incident)? = events[6] else { return XCTFail("복구 이벤트 없음") }
        XCTAssertEqual(incident.duration, 40)
        XCTAssertEqual(incident.spans.count, 2)
    }

    func testSleepResetsPendingFailures() {
        let events = run([(0, bad), (10, bad), (3600, bad)])
        XCTAssertTrue(events.allSatisfy { $0 == nil })
    }

    func testRecoveredDuringSleep() {
        let events = run([(0, bad), (10, bad), (20, bad), (3620, ok), (3630, ok)])
        guard case .recovered(let incident)? = events[4] else { return XCTFail("복구 이벤트 없음") }
        XCTAssertEqual(incident.end, at(20))
        XCTAssertEqual(incident.duration, 20)
    }
}
