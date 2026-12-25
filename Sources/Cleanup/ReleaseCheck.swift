import Foundation

/// GitHub Releases에서 읽은 새 버전
struct Release: Equatable, Sendable {
    var version: String
    var page: URL
}

enum ReleaseCheck {
    static let repository = "samheuk7/corewise"
    /// 베타 버전은 releases/latest에 나오지 않으므로 목록을 읽는다.
    static let feed = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=10")!
    static let pages = URL(string: "https://github.com/\(repository)/releases")!

    /// "v1.4.0" → [1, 4, 0]. 숫자와 점 말고 다른 것이 있으면 nil.
    static func numbers(_ version: String) -> [Int]? {
        let text = version.hasPrefix("v") ? String(version.dropFirst()) : version
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var out: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p) else { return nil }
            out.append(n)
        }
        return out
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        guard var x = numbers(a), var y = numbers(b) else { return false }
        while x.count < y.count { x.append(0) }
        while y.count < x.count { y.append(0) }
        return y.lexicographicallyPrecedes(x)
    }

    /// 응답에서 지금 버전보다 새로운 것 중 가장 높은 버전. 읽을 수 없는 응답이면 오류.
    static func newest(in data: Data, current: String) throws -> Release? {
        struct Item: Decodable { var tag_name: String; var html_url: String; var draft: Bool? }
        var best: Release?
        for item in try JSONDecoder().decode([Item].self, from: data) where item.draft != true {
            guard isNewer(item.tag_name, than: best?.version ?? current) else { continue }
            // 이 저장소의 주소가 아니면 열지 않고 목록 페이지로 보낸다.
            let page = item.html_url.hasPrefix(pages.absoluteString + "/") ? URL(string: item.html_url) : nil
            best = Release(version: item.tag_name.hasPrefix("v") ? String(item.tag_name.dropFirst()) : item.tag_name, page: page ?? pages)
        }
        return best
    }
}
