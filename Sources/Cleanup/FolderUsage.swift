import Foundation

/// 폴더 바로 아래 항목별 용량과, 그 안에 있는 큰 파일
struct FolderUsage: Sendable {
    struct Entry: Identifiable, Hashable, Sendable {
        var id: String { path }
        var path: String
        var size: Int64
        var fileCount: Int
        /// 안으로 들어가 볼 수 있는 폴더인지 (파일과 패키지는 아님)
        var canOpen: Bool
        var name: String { (path as NSString).lastPathComponent }
    }

    struct LargeFile: Identifiable, Hashable, Sendable {
        var id: String { path }
        var path: String
        var stamp: FileStamp
        var name: String { (path as NSString).lastPathComponent }
    }

    var root: String
    var entries: [Entry]
    var largeFiles: [LargeFile]
    var skipped: FileWalk.Skipped
    var total: Int64 { entries.reduce(0) { $0 + $1.size } }

    static let largeFileSize: Int64 = 100_000_000
    static let maxLargeFiles = 200

    /// 하드 링크는 한 번만 센다. progress는 지금까지 센 파일 수.
    static func scan(_ root: String, largeFrom: Int64 = largeFileSize,
                     progress: (Int) -> Void = { _ in }) throws -> FolderUsage {
        struct FileID: Hashable { var device: UInt64, inode: UInt64 }
        let names = try FileManager.default.contentsOfDirectory(atPath: root)
        let rootDevice = FileStamp(path: root)?.device
        // macOS 시스템 볼륨에서는 /Users, /Applications 등이 다른 장치 번호의 데이터 볼륨에 있으므로 함께 센다.
        let onSystemVolume = rootDevice == FileStamp(path: "/")?.device
        let dataDevice = onSystemVolume ? FileStamp(path: "/System/Volumes/Data")?.device : nil
        var linked = Set<FileID>()
        var usage = FolderUsage(root: root, entries: [], largeFiles: [], skipped: .init())
        var seen = 0

        for name in names {
            try Task.checkCancellation()
            let path = root == "/" ? "/" + name : root + "/" + name
            guard let stamp = FileStamp(path: path) else { usage.skipped.unreadable += 1; continue }
            guard stamp.device == rootDevice || stamp.device == dataDevice else { continue }
            if stamp.isCloudOnly { usage.skipped.cloudOnly += 1; continue }
            guard stamp.kind == .file || stamp.kind == .folder else { continue }

            let isPackage = stamp.kind == .folder && FileStamp.isPackage(path)
            var entry = Entry(path: path, size: 0, fileCount: 0, canOpen: stamp.kind == .folder && !isPackage)
            func count(_ stamp: FileStamp) {
                seen += 1
                if seen.isMultiple(of: 500) { progress(seen) }
                if stamp.linkCount > 1, !linked.insert(FileID(device: stamp.device, inode: stamp.inode)).inserted { return }
                entry.size += stamp.allocated
                entry.fileCount += 1
            }
            if stamp.kind == .file {
                count(stamp)
                if stamp.allocated >= largeFrom { usage.largeFiles.append(LargeFile(path: path, stamp: stamp)) }
            } else {
                // 패키지 안의 파일은 따로 지우면 앱이나 보관함이 망가지므로 큰 파일 목록에 넣지 않는다.
                var packages: [String] = []
                usage.skipped = try usage.skipped + FileWalk.files(in: path, includeHidden: true, enterPackages: isPackage, skip: {
                    guard !isPackage, FileStamp(path: $0)?.kind == .folder, FileStamp.isPackage($0) else { return false }
                    packages.append($0)
                    return true
                }) { file, stamp in
                    count(stamp)
                    if !isPackage, stamp.allocated >= largeFrom { usage.largeFiles.append(LargeFile(path: file, stamp: stamp)) }
                }
                for package in packages {
                    usage.skipped = try usage.skipped + FileWalk.files(in: package, includeHidden: true, enterPackages: true) { _, stamp in
                        count(stamp)
                    }
                }
            }
            usage.entries.append(entry)
        }
        usage.entries.sort { ($0.size, $1.name) > ($1.size, $0.name) }
        usage.largeFiles.sort { $0.stamp.allocated > $1.stamp.allocated }
        usage.largeFiles = Array(usage.largeFiles.prefix(maxLargeFiles))
        return usage
    }
}
