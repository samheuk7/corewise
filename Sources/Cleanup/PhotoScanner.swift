import CoreGraphics
import Foundation
import ImageIO

struct SimilarPhotos: Identifiable, Sendable {
    struct Photo: Identifiable, Hashable, Sendable {
        var id: String { path }
        var path: String
        var stamp: FileStamp
        var width: Int
        var height: Int
        var name: String { (path as NSString).lastPathComponent }
    }

    var id: String { photos[0].path }
    var photos: [Photo]
}

enum PhotoScanner {
    struct Report: Sendable {
        var groups: [SimilarPhotos]
        var photoCount: Int
        var reachedLimit: Bool
        var skipped: FileWalk.Skipped
    }

    static let maxPhotos = 3000
    private static let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp", "avif"]

    /// 사진 보관함(.photoslibrary) 안은 사진 앱이 관리하므로 들어가지 않는다.
    static func scan(_ root: String, skip: (String) -> Bool = { _ in false },
                     progress: (Int, Int) -> Void = { _, _ in }) throws -> Report {
        var files: [(path: String, stamp: FileStamp)] = []
        var skipped = try FileWalk.files(in: root, includeHidden: false, enterPackages: false, skip: skip) { path, stamp in
            if extensions.contains((path as NSString).pathExtension.lowercased()) { files.append((path, stamp)) }
        }
        files.sort { $0.path < $1.path }
        let reachedLimit = files.count > maxPhotos
        files = Array(files.prefix(maxPhotos))

        var photos: [SimilarPhotos.Photo] = []
        var prints: [PhotoPrint] = []
        for (index, file) in files.enumerated() {
            try Task.checkCancellation()
            if index.isMultiple(of: 20) { progress(index, files.count) }
            autoreleasepool {
                guard let (print, width, height) = read(file.path) else { skipped.unreadable += 1; return }
                photos.append(.init(path: file.path, stamp: file.stamp, width: width, height: height))
                prints.append(print)
            }
        }
        // 해상도가 높은 사진을 앞에 둔다.
        let groups = try PhotoPrint.groups(prints).map { group in
            SimilarPhotos(photos: group.map { photos[$0] }.sorted {
                ($0.width * $0.height, $0.stamp.size) > ($1.width * $1.height, $1.stamp.size)
            })
        }
        return Report(groups: groups, photoCount: files.count, reachedLimit: reachedLimit, skipped: skipped)
    }

    static func thumbnail(_ path: String, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        return thumbnail(source, maxPixel: maxPixel)
    }

    private static func thumbnail(_ source: CGImageSource, maxPixel: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // 회전 정보를 적용
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func read(_ path: String) -> (PhotoPrint, Int, Int)? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (info[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (info[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              let small = thumbnail(source, maxPixel: 128),
              let rgba = pixels(small),
              let print = PhotoPrint(rgba: rgba, width: small.width, height: small.height) else { return nil }
        return (print, width, height)
    }

    private static func pixels(_ image: CGImage) -> [UInt8]? {
        let side = PhotoPrint.side
        var data = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let area = CGRect(x: 0, y: 0, width: side, height: side)
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)   // 투명한 부분은 흰색으로
            context.fill(area)
            context.interpolationQuality = .high
            context.draw(image, in: area)
            return true
        }
        return drawn ? data : nil
    }
}
