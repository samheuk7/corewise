import XCTest
@testable import CorewiseCleanup

final class FolderUsageTests: TemporaryFolderTestCase {
    func testSortsBySizeAndCountsNestedAndHiddenFiles() throws {
        try write("small.bin", bytes(1, 10_000))
        try write("big/one.bin", bytes(1, 400_000))
        try write("big/.hidden/two.bin", bytes(1, 400_000))
        let usage = try FolderUsage.scan(root)
        XCTAssertEqual(usage.entries.map(\.name), ["big", "small.bin"])
        XCTAssertEqual(usage.entries[0].fileCount, 2)
        XCTAssertGreaterThanOrEqual(usage.entries[0].size, 800_000)
        XCTAssertTrue(usage.entries[0].canOpen)
        XCTAssertFalse(usage.entries[1].canOpen)
    }

    func testHardLinkIsCountedOnce() throws {
        let a = try write("a.bin", bytes(1, 400_000))
        try FileManager.default.linkItem(atPath: a, toPath: root + "/b.bin")
        XCTAssertLessThan(try FolderUsage.scan(root).total, 800_000)
    }

    func testLargeFilesAreListedLargestFirst() throws {
        try write("sub/large.bin", bytes(1, 600_000))
        try write("larger.bin", bytes(1, 900_000))
        try write("small.bin", bytes(1, 1_000))
        XCTAssertEqual(try FolderUsage.scan(root, largeFrom: 500_000).largeFiles.map(\.name), ["larger.bin", "large.bin"])
    }

    func testSymbolicLinkIsNotFollowed() throws {
        try write("real/file.bin", bytes(1, 400_000))
        try FileManager.default.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + "/real")
        XCTAssertEqual(try FolderUsage.scan(root).entries.map(\.name), ["real"])
    }
}
