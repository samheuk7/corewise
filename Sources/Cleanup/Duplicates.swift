import CryptoKit
import Foundation

/// 내용이 완전히 같은 파일 묶음
struct DuplicateGroup: Identifiable, Hashable, Sendable {
    struct File: Identifiable, Hashable, Sendable {
        var id: String { path }
        var path: String
        var stamp: FileStamp
        var name: String { (path as NSString).lastPathComponent }
        var folder: String { (path as NSString).deletingLastPathComponent }
    }

    var id: String
    var size: Int64
    var files: [File]
    /// 하나만 남길 때 줄어드는 크기
    var extraSize: Int64 { size * Int64(max(0, files.count - 1)) }
}

enum Duplicates {
    struct Report: Sendable {
        var groups: [DuplicateGroup]
        var fileCount: Int
        var skipped: FileWalk.Skipped
    }

    enum Progress: Sendable { case listing(Int), comparing(Int, of: Int) }

    private static let headLength = 64 * 1024

    /// 크기 → 앞부분 → 전체 내용 순서로 좁혀, 꼭 필요한 파일만 끝까지 읽는다.
    static func scan(_ root: String, minSize: Int64, skip: (String) -> Bool = { _ in false },
                     progress: (Progress) -> Void = { _ in }) throws -> Report {
        struct FileID: Hashable { var device: UInt64, inode: UInt64 }
        var bySize: [Int64: [DuplicateGroup.File]] = [:]
        var linked = Set<FileID>()
        var count = 0
        let skipped = try FileWalk.files(in: root, includeHidden: false, enterPackages: false, skip: skip) { path, stamp in
            count += 1
            if count.isMultiple(of: 500) { progress(.listing(count)) }
            guard stamp.size > 0, stamp.size >= minSize else { return }
            // 하드 링크는 같은 파일의 다른 이름이라 지워도 공간이 늘지 않는다.
            if stamp.linkCount > 1, !linked.insert(FileID(device: stamp.device, inode: stamp.inode)).inserted { return }
            bySize[stamp.size, default: []].append(.init(path: path, stamp: stamp))
        }

        let sameSize = bySize.values.filter { $0.count > 1 }
        let total = sameSize.reduce(0) { $0 + $1.count }
        var done = 0
        var groups: [DuplicateGroup] = []
        for files in sameSize {
            for sameHead in try split(files, limit: headLength) {
                for (digest, same) in try hashed(sameHead, limit: nil) where same.count > 1 {
                    // 스캔하는 사이에 바뀐 파일은 뺀다.
                    let steady = same.filter { FileStamp(path: $0.path) == $0.stamp }
                    guard steady.count > 1 else { continue }
                    groups.append(DuplicateGroup(id: digest, size: steady[0].stamp.size, files: steady.sorted(by: olderFirst)))
                }
            }
            done += files.count
            progress(.comparing(done, of: total))
        }
        groups.sort { ($0.extraSize, $1.id) > ($1.extraSize, $0.id) }
        return Report(groups: groups, fileCount: count, skipped: skipped)
    }

    struct Check: Equatable, Sendable {
        var removable: [String] = []
        /// 스캔한 뒤 바뀌었거나 사라져서 옮기지 않을 파일
        var changed: [String] = []
        /// 남길 파일이 하나도 확인되지 않아 묶음 전체를 그대로 둠
        var noKeeper = false
    }

    /// 옮기기 직전 확인. 남길 파일이 그대로 있고 내용도 같은 파일만 옮길 수 있다.
    static func check(_ group: DuplicateGroup, selected: Set<String>) -> Check {
        var result = Check()
        let targets = group.files.filter { selected.contains($0.path) }
        guard !targets.isEmpty else { return result }
        guard group.files.contains(where: { !selected.contains($0.path) && isIntact($0, digest: group.id) }) else {
            result.noKeeper = true
            return result
        }
        for file in targets {
            if isIntact(file, digest: group.id) { result.removable.append(file.path) } else { result.changed.append(file.path) }
        }
        return result
    }

    private static func isIntact(_ file: DuplicateGroup.File, digest: String) -> Bool {
        FileStamp(path: file.path) == file.stamp && (try? self.digest(of: file.path, limit: nil)) == digest
            && FileStamp(path: file.path) == file.stamp
    }

    private static func olderFirst(_ a: DuplicateGroup.File, _ b: DuplicateGroup.File) -> Bool {
        (a.stamp.modifiedSeconds, a.path) < (b.stamp.modifiedSeconds, b.path)
    }

    private static func split(_ files: [DuplicateGroup.File], limit: Int) throws -> [[DuplicateGroup.File]] {
        guard let first = files.first, first.stamp.size > Int64(limit) else { return [files] }
        return try hashed(files, limit: limit).values.filter { $0.count > 1 }
    }

    private static func hashed(_ files: [DuplicateGroup.File], limit: Int?) throws -> [String: [DuplicateGroup.File]] {
        var out: [String: [DuplicateGroup.File]] = [:]
        for file in files {
            if let digest = try digest(of: file.path, limit: limit) { out[digest, default: []].append(file) }
        }
        return out
    }

    /// 파일 내용의 SHA-256. 읽을 수 없으면 nil.
    static func digest(of path: String, limit: Int?) throws -> String? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var hasher = SHA256()
        var left = limit ?? Int.max
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        while left > 0 {
            try Task.checkCancellation()
            let got = read(fd, &buffer, min(buffer.count, left))
            if got < 0 { return nil }
            if got == 0 { break }
            buffer.withUnsafeBytes { hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0[0..<got])) }
            left -= got
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
