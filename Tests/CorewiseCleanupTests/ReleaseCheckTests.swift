import XCTest
@testable import CorewiseCleanup

final class ReleaseCheckTests: XCTestCase {
    func testVersionOrder() {
        XCTAssertTrue(ReleaseCheck.isNewer("v1.10.0", than: "1.9.9"))
        XCTAssertTrue(ReleaseCheck.isNewer("2", than: "1.3.2"))
        XCTAssertFalse(ReleaseCheck.isNewer("1.3.2", than: "1.3.2"))
        XCTAssertFalse(ReleaseCheck.isNewer("1.4", than: "1.4.0"))
        XCTAssertFalse(ReleaseCheck.isNewer("1.3.1", than: "1.3.2"))
        for bad in ["", "v", "1..2", "1.2-beta", "latest", "1.2.3.4.5"] { XCTAssertNil(ReleaseCheck.numbers(bad), bad) }
    }

    private func newest(_ json: String) throws -> Release? {
        try ReleaseCheck.newest(in: Data(json.utf8), current: "1.3.2")
    }

    func testPicksTheHighestPublishedVersion() throws {
        let page = "https://github.com/samheuk7/corewise/releases/tag/"
        let found = try newest("""
        [{"tag_name":"v1.4.0","html_url":"\(page)v1.4.0","draft":false,"prerelease":true},
         {"tag_name":"v9.0.0","html_url":"\(page)v9.0.0","draft":true},
         {"tag_name":"nightly","html_url":"\(page)nightly"},
         {"tag_name":"v1.5.0","html_url":"\(page)v1.5.0"}]
        """)
        XCTAssertEqual(found, Release(version: "1.5.0", page: URL(string: page + "v1.5.0")!))
    }

    func testNoNewVersion() throws {
        XCTAssertNil(try newest(#"[{"tag_name":"v1.3.2","html_url":"x"}]"#))
        XCTAssertNil(try newest("[]"))
        XCTAssertThrowsError(try newest(#"{"message":"rate limited"}"#))
    }

    func testForeignAddressIsNotOpened() throws {
        XCTAssertEqual(try newest(#"[{"tag_name":"v2.0.0","html_url":"https://example.com/x"}]"#)?.page, ReleaseCheck.pages)
    }
}
