import XCTest
@testable import CorewiseInternet

final class IncidentStoreTests: XCTestCase {
    private var folder = FileManager.default.temporaryDirectory
    private var fileURL: URL { folder.appendingPathComponent("incidents.jsonl") }
    private var store: IncidentStore { IncidentStore(fileURL: fileURL) }

    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        return c
    }()

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("CorewiseTests-" + UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        let parts = DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? .distantPast
    }

    private func incident(from start: Date, to end: Date, isOpen: Bool = false) -> Incident {
        Incident(cause: .beyondRouter, spans: [DateSpan(start: start, end: end)], isOpen: isOpen)
    }

    private func appendRaw(_ text: String) throws {
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        _ = try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    func testRoundTrip() throws {
        var saved = incident(from: date(1, 5, 9, 0), to: date(1, 5, 9, 8))
        saved.cause = .interfaceOnly(.wifi)
        try store.save(saved)
        XCTAssertEqual(store.load(), [saved])
    }

    func testLatestLineWins() throws {
        var item = incident(from: date(1, 5, 9, 0), to: date(1, 5, 9, 1), isOpen: true)
        try store.save(item)
        item.isOpen = false
        try store.save(item)
        XCTAssertEqual(store.load(), [item])
    }

    func testCorruptLastLineIsSkipped() throws {
        try store.save(incident(from: date(1, 5, 9, 0), to: date(1, 5, 9, 1)))
        try store.save(incident(from: date(1, 6, 9, 0), to: date(1, 6, 9, 1)))
        try appendRaw("{\"id\":")
        XCTAssertEqual(store.load().count, 2)
    }

    func testSaveAfterCorruptLastLine() throws {
        try store.save(incident(from: date(1, 5, 9, 0), to: date(1, 5, 9, 1)))
        try store.save(incident(from: date(1, 6, 9, 0), to: date(1, 6, 9, 1)))
        try appendRaw("{\"id\":")
        try store.save(incident(from: date(1, 7, 9, 0), to: date(1, 7, 9, 1)))
        XCTAssertEqual(store.load().count, 3)
    }

    func testMonthBoundary() {
        let list = [incident(from: date(1, 31, 23, 50), to: date(2, 1, 0, 20))]
        let january = IncidentStore.total(list, inMonthOf: date(1, 15, 0, 0), calendar: calendar)
        let february = IncidentStore.total(list, inMonthOf: date(2, 15, 0, 0), calendar: calendar)
        XCTAssertEqual(january.count, 1)
        XCTAssertEqual(january.duration, 600)
        XCTAssertEqual(february.count, 1)
        XCTAssertEqual(february.duration, 1200)
    }

    func testPrune() throws {
        let day: TimeInterval = 86_400
        let now = date(6, 1, 12, 0)
        let old = now.addingTimeInterval(-91 * day)
        let recent = now.addingTimeInterval(-89 * day)
        let kept = incident(from: recent, to: recent.addingTimeInterval(60))
        try store.save(incident(from: old, to: old.addingTimeInterval(60)))
        try store.save(kept)
        try store.prune(before: now.addingTimeInterval(-90 * day))
        XCTAssertEqual(store.load(), [kept])
    }

    func testOngoingIncidentIsSavedOncePerMinute() {
        var throttle = IncidentSaveThrottle()
        let start = date(1, 1, 0, 0)
        var item = Incident(cause: .beyondRouter, spans: [DateSpan(start: start, end: start)], isOpen: true)
        var saves = 0
        for s in stride(from: 0.0, through: 600, by: 10) {
            item.spans[0].end = start.addingTimeInterval(s)
            if throttle.shouldSave(item) { saves += 1 }
        }
        XCTAssertEqual(saves, 11)
        // 원인이 바뀌거나 끝나면 바로 저장
        item.cause = .interfaceOnly(.wifi)
        XCTAssertTrue(throttle.shouldSave(item))
        XCTAssertFalse(throttle.shouldSave(item))
        item.isOpen = false
        XCTAssertTrue(throttle.shouldSave(item))
    }
}
