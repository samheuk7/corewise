import Foundation
import XCTest

/// 테스트마다 새로 만들고 끝나면 지우는 폴더
class TemporaryFolderTestCase: XCTestCase {
    private(set) var root = ""

    override func setUpWithError() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("corewise-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        root = url.path
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: root)
    }

    @discardableResult
    func write(_ name: String, _ data: Data) throws -> String {
        let path = root + "/" + name
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: path))
        return path
    }

    func bytes(_ value: UInt8, _ count: Int) -> Data { Data(repeating: value, count: count) }
}
