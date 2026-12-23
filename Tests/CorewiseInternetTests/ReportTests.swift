import XCTest
@testable import CorewiseInternet

final class ReportTests: XCTestCase {
    private let seoul = TimeZone(identifier: "Asia/Seoul") ?? .current

    /// 앱에 들어가는 통신사 정보 파일을 그대로 검사한다.
    private func loadCarriers() throws -> [Carrier] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try Carrier.load(from: root.appendingPathComponent("Resources/carriers.json"))
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        let parts = DateComponents(year: 2026, month: 12, day: 23, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? .distantPast
    }

    private func incident(_ cause: Diagnosis = .beyondRouter, isOpen: Bool = false) -> Incident {
        Incident(cause: cause, spans: [DateSpan(start: at(17, 42), end: at(17, 50))], isOpen: isOpen)
    }

    private func carrier(_ id: String) throws -> Carrier {
        try XCTUnwrap(loadCarriers().first { $0.id == id })
    }

    func testAllCarriersLoad() throws {
        let all = try loadCarriers()
        XCTAssertEqual(all.map(\.id), ["skb", "kt", "lgu"])
        XCTAssertEqual(all.map(\.supportPhone.value), ["106", "100", "101"])
        XCTAssertEqual(all.map { $0.minimumMbps.value["500"] }, [250, 250, 250])
    }

    func testUnverifiedValuesAreMarked() throws {
        XCTAssertTrue(try carrier("kt").minimumMbps.verified)
        XCTAssertFalse(try carrier("lgu").minimumMbps.verified)
        XCTAssertNil(try carrier("lgu").speedTestURL)
    }

    func testCanReport() {
        XCTAssertTrue(ReportBuilder.canReport(.beyondRouter, routerIsFromCarrier: false))
        for cause in [Diagnosis.router, .indeterminate] {
            XCTAssertTrue(ReportBuilder.canReport(cause, routerIsFromCarrier: true))
            XCTAssertFalse(ReportBuilder.canReport(cause, routerIsFromCarrier: false))
        }
        for cause in [Diagnosis.normal, .offline, .noAddress, .dns, .interfaceOnly(.wifi)] {
            XCTAssertFalse(ReportBuilder.canReport(cause, routerIsFromCarrier: true))
        }
    }

    func testShortTextExact() throws {
        let text = ReportBuilder.shortText(incident(), carrier: try carrier("skb"),
                                           planMbps: 500, timeZone: seoul)
        XCTAssertEqual(text, """
        인터넷 끊김으로 점검을 요청합니다. (SK브로드밴드 500M)
        발생 2026-12-23 17:42 / 복구 2026-12-23 17:50 / 지속 8분
        공유기까지는 정상이었고, 그 바깥(모뎀 또는 회선)에서 연결되지 않았습니다.
        사용자 Mac에서 측정한 참고 자료이며, 통신사 공식 측정 결과가 아닙니다.
        """)
    }

    func testOpenIncident() throws {
        let text = ReportBuilder.shortText(incident(isOpen: true), carrier: try carrier("kt"),
                                           planMbps: 1000, timeZone: seoul)
        XCTAssertTrue(text.contains("복구 진행 중"))
        XCTAssertTrue(text.contains("KT 1G"))
    }

    func testCSVHeader() {
        let lines = ReportBuilder.csv([incident()], timeZone: seoul).components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], "\u{FEFF}시작,복구,지속(초),원인")
        XCTAssertEqual(lines[1], "2026-12-23 17:42:00,2026-12-23 17:50:00,480,공유기 바깥(모뎀·회선)")
    }

    func testFullTextSkipsWifiOnly() throws {
        let text = ReportBuilder.fullText([incident(), incident(.interfaceOnly(.wifi))],
                                          carrier: try carrier("skb"), planMbps: 500,
                                          month: at(12, 0), routerIsFromCarrier: false,
                                          timeZone: seoul)
        XCTAssertTrue(text.contains("장애 1회 · 합계 8분"))
        XCTAssertFalse(text.contains("와이파이"))
    }
}
