import XCTest
@testable import CorewiseCleanup

final class DuplicatesTests: TemporaryFolderTestCase {
    private func scan(minSize: Int64 = 1, skip: (String) -> Bool = { _ in false }) throws -> [DuplicateGroup] {
        try Duplicates.scan(root, minSize: minSize, skip: skip).groups
    }

    func testFindsSameContentInDifferentFolders() throws {
        try write("a.txt", bytes(1, 100))
        try write("sub/b.txt", bytes(1, 100))
        try write("c.txt", bytes(2, 100))
        let groups = try scan()
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0].files.map(\.name)), ["a.txt", "b.txt"])
        XCTAssertEqual(groups[0].extraSize, 100)
    }

    func testSameHeadButDifferentTailIsNotDuplicate() throws {
        var other = bytes(1, 200_000)
        other[199_999] = 9
        try write("a", bytes(1, 200_000))
        try write("b", other)
        XCTAssertTrue(try scan().isEmpty)
    }

    func testLargeDuplicatesAreFound() throws {
        try write("a", bytes(1, 2_500_000))
        try write("b", bytes(1, 2_500_000))
        XCTAssertEqual(try scan().count, 1)
    }

    func testIgnoresEmptyHiddenSmallSkippedAndLinkedFiles() throws {
        try write("empty1", Data()); try write("empty2", Data())
        try write(".hidden/a", bytes(1, 500)); try write("visible", bytes(1, 500))
        try write("small1", bytes(2, 10)); try write("small2", bytes(2, 10))
        try write("skip/a", bytes(3, 500)); try write("kept", bytes(3, 500))
        let original = try write("original", bytes(4, 500))
        try FileManager.default.linkItem(atPath: original, toPath: root + "/hardlink")
        try FileManager.default.createSymbolicLink(atPath: root + "/symlink", withDestinationPath: original)
        let skipped = root + "/skip"
        XCTAssertTrue(try scan(minSize: 100, skip: { $0 == skipped }).isEmpty)
    }

    func testCheckAllowsOnlySelectedCopies() throws {
        let a = try write("a", bytes(1, 100)), b = try write("b", bytes(1, 100))
        let group = try XCTUnwrap(scan().first)
        let check = Duplicates.check(group, selected: [b])
        XCTAssertEqual(check.removable, [b])
        XCTAssertFalse(check.removable.contains(a))
    }

    func testCheckRefusesWhenEveryCopyIsSelected() throws {
        let a = try write("a", bytes(1, 100)), b = try write("b", bytes(1, 100))
        let check = Duplicates.check(try XCTUnwrap(scan().first), selected: [a, b])
        XCTAssertTrue(check.noKeeper)
        XCTAssertTrue(check.removable.isEmpty)
    }

    func testCheckRefusesWhenKeeperIsGoneOrChanged() throws {
        let a = try write("a", bytes(1, 100)), b = try write("b", bytes(1, 100))
        let group = try XCTUnwrap(scan().first)
        try write("a", bytes(2, 100))
        XCTAssertTrue(Duplicates.check(group, selected: [b]).noKeeper)
        try FileManager.default.removeItem(atPath: a)
        XCTAssertTrue(Duplicates.check(group, selected: [b]).noKeeper)
    }

    func testCheckLeavesChangedCopy() throws {
        try write("a", bytes(1, 100))
        let b = try write("b", bytes(1, 100)), c = try write("c", bytes(1, 100))
        let group = try XCTUnwrap(scan().first)
        try write("b", bytes(1, 101))
        let check = Duplicates.check(group, selected: [b, c])
        XCTAssertEqual(check.changed, [b])
        XCTAssertEqual(check.removable, [c])
    }
}
