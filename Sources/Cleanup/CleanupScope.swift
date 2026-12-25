import Foundation

/// 사용자가 직접 만든 파일이 아니라 macOS나 앱이 관리하는 위치. 중복·큰 파일·비슷한 사진 정리에서 뺀다.
enum CleanupScope {
    private static let systemRoots = [
        "/System", "/Library", "/Applications", "/usr", "/bin", "/sbin", "/opt", "/private",
        "/var", "/etc", "/tmp", "/cores", "/dev",
    ]

    static func isProtected(_ path: String, home: String) -> Bool {
        let roots = systemRoots + [home + "/Library", home + "/Applications", home + "/.Trash"]
        return roots.contains { isSame(path, orInside: $0) }
    }

    /// 정리 기능에서 고를 수 있는 폴더인지
    static func canScan(_ path: String, home: String) -> Bool {
        path != "/" && !isProtected(path, home: home)
    }

    static func isSame(_ path: String, orInside root: String) -> Bool {
        path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }
}

/// 사용자가 정한 "지우지 않을 항목" 목록
struct Exclusions: Equatable, Sendable {
    private(set) var paths: [String]

    init(_ paths: [String] = []) {
        self.paths = Array(Set(paths.compactMap(Self.normalize))).sorted()
    }

    mutating func add(_ path: String) { self = Exclusions(paths + [path]) }
    mutating func remove(_ path: String) { paths.removeAll { $0 == path } }

    /// 제외한 항목 자체와 그 안의 항목. 제외한 항목을 품은 상위 폴더도 통째로 지우면 함께 사라지므로 막는다.
    func blocksRemoval(of path: String) -> Bool {
        paths.contains { CleanupScope.isSame(path, orInside: $0) || CleanupScope.isSame($0, orInside: path) }
    }

    /// 스캔할 때 건너뛸 항목. 상위 폴더에는 들어가야 하므로 제외한 항목과 그 안쪽만 해당한다.
    func skips(_ path: String) -> Bool {
        paths.contains { CleanupScope.isSame(path, orInside: $0) }
    }

    /// "/"를 넣으면 아무것도 정리할 수 없으므로 받지 않는다.
    private static func normalize(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        let clean = URL(fileURLWithPath: path).standardizedFileURL.path
        return clean == "/" ? nil : clean
    }
}
