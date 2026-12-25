import Foundation

/// 폴더 안의 파일을 차례로 방문한다. 심볼릭 링크와 다른 디스크는 따라가지 않고, 내려받지 않은 클라우드 파일은 건너뛴다.
enum FileWalk {
    struct Skipped: Equatable, Sendable {
        var unreadable = 0
        var cloudOnly = 0

        static func + (a: Skipped, b: Skipped) -> Skipped {
            Skipped(unreadable: a.unreadable + b.unreadable, cloudOnly: a.cloudOnly + b.cloudOnly)
        }
    }

    /// - Parameters:
    ///   - includeHidden: 점(.)으로 시작하는 항목도 방문
    ///   - enterPackages: 앱·사진 보관함 같은 패키지 안으로 들어감
    ///   - skip: true를 돌려주면 그 항목과 하위 항목을 방문하지 않음
    static func files(
        in root: String, includeHidden: Bool, enterPackages: Bool,
        skip: (String) -> Bool = { _ in false },
        visit: (String, FileStamp) throws -> Void
    ) throws -> Skipped {
        var skipped = Skipped()
        guard let top = FileStamp(path: root), top.kind == .folder else {
            skipped.unreadable = 1
            return skipped
        }
        var folders = [root]
        while let folder = folders.popLast() {
            try Task.checkCancellation()
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else {
                skipped.unreadable += 1
                continue
            }
            for name in names where includeHidden || !name.hasPrefix(".") {
                let path = folder == "/" ? "/" + name : folder + "/" + name
                if skip(path) { continue }
                guard let stamp = FileStamp(path: path) else { skipped.unreadable += 1; continue }
                guard stamp.device == top.device else { continue }
                if stamp.isCloudOnly { skipped.cloudOnly += 1; continue }
                switch stamp.kind {
                case .folder:
                    if enterPackages || !FileStamp.isPackage(path) { folders.append(path) }
                case .file:
                    try visit(path, stamp)
                case .link, .other:
                    break
                }
            }
        }
        return skipped
    }
}
