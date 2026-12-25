import Darwin
import Foundation

/// lstat 한 번으로 읽는 파일 정보. 지우기 직전에 다시 읽어 그 사이 파일이 바뀌었는지도 확인한다.
struct FileStamp: Hashable, Sendable {
    enum Kind: Hashable, Sendable { case file, folder, link, other }

    var kind: Kind
    var device: UInt64
    var inode: UInt64
    var linkCount: Int
    var size: Int64
    /// 디스크에서 실제로 차지하는 크기
    var allocated: Int64
    var modifiedSeconds: Int64
    var modifiedNanoseconds: Int64
    /// iCloud 등에만 있고 이 Mac에는 내려받지 않은 항목. 읽으면 내려받기가 시작되므로 건드리지 않는다.
    var isCloudOnly: Bool

    var modified: Date { Date(timeIntervalSince1970: TimeInterval(modifiedSeconds)) }

    init?(path: String) {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        switch info.st_mode & S_IFMT {
        case S_IFREG: kind = .file
        case S_IFDIR: kind = .folder
        case S_IFLNK: kind = .link
        default: kind = .other
        }
        device = UInt64(bitPattern: Int64(info.st_dev))
        inode = UInt64(info.st_ino)
        linkCount = Int(info.st_nlink)
        size = Int64(info.st_size)
        allocated = Int64(info.st_blocks) * 512
        modifiedSeconds = Int64(info.st_mtimespec.tv_sec)
        modifiedNanoseconds = Int64(info.st_mtimespec.tv_nsec)
        isCloudOnly = info.st_flags & UInt32(SF_DATALESS) != 0
    }

    /// 앱이나 사진 보관함처럼 Finder가 파일 하나로 보여 주는 폴더
    static func isPackage(_ path: String) -> Bool {
        guard !(path as NSString).pathExtension.isEmpty else { return false }
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isPackageKey])
        return values?.isPackage == true
    }
}
