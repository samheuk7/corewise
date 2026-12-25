import Foundation

/// 사진을 9×9로 줄여 만든 특징값. 옆 칸과 아래 칸으로 갈 때 밝아지는지를 한 칸에 1비트씩 기록한다.
/// 크기를 바꾸거나 다시 압축한 사진도 특징값은 거의 같다.
struct PhotoPrint: Equatable, Sendable {
    static let side = 9

    var across: UInt64 = 0
    var down: UInt64 = 0
    var color: [Double]
    var aspect: Double

    /// rgba: 9×9 픽셀, 한 픽셀에 4바이트
    init?(rgba: [UInt8], width: Int, height: Int) {
        let side = Self.side
        guard rgba.count == side * side * 4, width > 0, height > 0 else { return nil }
        aspect = Double(width) / Double(height)
        var sum = [0.0, 0.0, 0.0]
        var light = [Double](repeating: 0, count: side * side)
        for i in 0..<(side * side) {
            let r = Double(rgba[i * 4]), g = Double(rgba[i * 4 + 1]), b = Double(rgba[i * 4 + 2])
            sum[0] += r; sum[1] += g; sum[2] += b
            light[i] = 0.299 * r + 0.587 * g + 0.114 * b
        }
        color = sum.map { $0 / Double(side * side) }
        for row in 0..<8 {
            for column in 0..<8 {
                let i = row * side + column
                let bit = UInt64(1) << UInt64(row * 8 + column)
                if light[i + 1] > light[i] + 2 { across |= bit }
                if light[i + side] > light[i] + 2 { down |= bit }
            }
        }
    }

    /// 다른 비트 수 (0~128)
    func distance(to other: PhotoPrint) -> Int {
        (across ^ other.across).nonzeroBitCount + (down ^ other.down).nonzeroBitCount
    }

    /// 단색에 가까운 그림은 특징이 없어 색이 거의 같을 때만 비슷하다고 본다.
    private var isPlain: Bool { across.nonzeroBitCount + down.nonzeroBitCount < 10 }

    func isSimilar(to other: PhotoPrint) -> Bool {
        guard abs(aspect - other.aspect) / max(aspect, other.aspect) <= 0.05 else { return false }
        let colorGap = zip(color, other.color).map { abs($0 - $1) }.max() ?? 0
        guard colorGap <= (isPlain || other.isPlain ? 4 : 24) else { return false }
        return distance(to: other) <= 14
    }

    /// 묶음마다 첫 사진과 비교한다. 조금씩 다른 사진이 꼬리를 물고 한 묶음이 되는 일을 막기 위해서다.
    static func groups(_ prints: [PhotoPrint]) throws -> [[Int]] {
        var used = [Bool](repeating: false, count: prints.count)
        var out: [[Int]] = []
        for i in prints.indices where !used[i] {
            try Task.checkCancellation()
            var group = [i]
            for j in prints.indices.dropFirst(i + 1) where !used[j] && prints[i].isSimilar(to: prints[j]) {
                group.append(j)
                used[j] = true
            }
            if group.count > 1 { out.append(group) }
        }
        return out
    }
}
