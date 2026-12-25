import XCTest
@testable import CorewiseCleanup

final class CleanupScopeTests: XCTestCase {
    private let home = "/Users/me"

    func testSystemAndAppDataAreProtected() {
        for path in ["/System/x", "/Library", "/Applications/A.app", "/private/tmp/a", "/Users/me/Library/Mail", "/Users/me/.Trash/a"] {
            XCTAssertTrue(CleanupScope.isProtected(path, home: home), path)
        }
        for path in ["/Users/me/Documents", "/Users/me/Library2", "/Volumes/USB/Library", "/Users/me"] {
            XCTAssertFalse(CleanupScope.isProtected(path, home: home), path)
        }
        XCTAssertFalse(CleanupScope.canScan("/", home: home))
        XCTAssertTrue(CleanupScope.canScan(home, home: home))
    }

    func testExclusionBlocksItselfInsideAndParent() {
        let list = Exclusions(["/Users/me/Work/keep"])
        XCTAssertTrue(list.blocksRemoval(of: "/Users/me/Work/keep"))
        XCTAssertTrue(list.blocksRemoval(of: "/Users/me/Work/keep/a"))
        XCTAssertTrue(list.blocksRemoval(of: "/Users/me/Work"))
        XCTAssertFalse(list.blocksRemoval(of: "/Users/me/Work/keep2"))
        XCTAssertFalse(list.skips("/Users/me/Work"))
        XCTAssertTrue(list.skips("/Users/me/Work/keep/a"))
    }

    func testExclusionsAreNormalized() {
        XCTAssertEqual(Exclusions(["/a/b/", "/a/b", "/a/c/../b", "relative", "/"]).paths, ["/a/b"])
        var list = Exclusions(["/a"])
        list.add("/b")
        list.remove("/a")
        XCTAssertEqual(list.paths, ["/b"])
    }

    func testDevCachesStayInsideHiddenHomeFolders() {
        for cache in DevCache.all {
            XCTAssertTrue(cache.path.hasPrefix("."), cache.path)
            XCTAssertTrue(cache.path.contains("/"), cache.path)
            XCTAssertFalse(cache.path.contains(".."), cache.path)
        }
        XCTAssertEqual(Set(DevCache.all.map(\.path)).count, DevCache.all.count)
    }
}
