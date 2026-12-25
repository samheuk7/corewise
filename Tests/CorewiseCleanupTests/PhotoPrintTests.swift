import XCTest
@testable import CorewiseCleanup

final class PhotoPrintTests: XCTestCase {
    private func photo(width: Int = 400, height: Int = 300, _ pixel: (Int, Int) -> Int) -> PhotoPrint {
        var rgba: [UInt8] = []
        for row in 0..<9 {
            for column in 0..<9 {
                let value = UInt8(min(255, max(0, pixel(row, column))))
                rgba += [value, value, value, 255]
            }
        }
        return PhotoPrint(rgba: rgba, width: width, height: height)!
    }

    private func wave(_ row: Int, _ column: Int) -> Int { (row * 37 + column * 71) % 200 }

    func testSlightlyBrighterCopyIsSimilar() {
        XCTAssertTrue(photo(wave).isSimilar(to: photo(width: 800, height: 600) { self.wave($0, $1) + 8 }))
    }

    func testDifferentPictureOrShapeIsNotSimilar() {
        XCTAssertFalse(photo(wave).isSimilar(to: photo { ($0 * 90 + $1 * 23) % 200 }))
        XCTAssertFalse(photo(wave).isSimilar(to: photo(width: 300, height: 400, wave)))
    }

    func testPlainPicturesNeedTheSameColor() {
        XCTAssertFalse(photo { _, _ in 100 }.isSimilar(to: photo { _, _ in 115 }))
        XCTAssertTrue(photo { _, _ in 100 }.isSimilar(to: photo { _, _ in 101 }))
    }

    func testGroups() throws {
        let prints = [photo(wave), photo { _, _ in 10 }, photo(wave), photo { _, _ in 200 }]
        XCTAssertEqual(try PhotoPrint.groups(prints), [[0, 2]])
    }

    func testRejectsWrongPixelCount() {
        XCTAssertNil(PhotoPrint(rgba: [0, 0, 0, 0], width: 1, height: 1))
    }
}
