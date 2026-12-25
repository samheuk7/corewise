import Foundation

/// 번역 표. 한국어 원문이 키이고, 값이 들어가는 자리는 `{1}`, `{2}` …로 적는다.
/// 번역이 없으면 원문을 그대로 쓴다.
struct Translation {
    var table: [String: String] = [:]
    /// 값이 들어가는 원문을 정규식으로 바꾼 것. "실패: {1}"처럼 고정된 글자로 시작하는 것, 고정된 글자가 많은 것부터 비교한다.
    private let patterns: [(regex: NSRegularExpression, value: String)]

    init(table: [String: String] = [:]) {
        self.table = table
        patterns = table.filter { $0.key.contains("{1}") }
            .sorted { Self.rank($0.key) > Self.rank($1.key) }
            .compactMap { key, value in Self.regex(key).map { ($0, value) } }
    }

    func text(_ key: String, _ values: [String] = []) -> String { Self.fill(table[key] ?? key, values) }

    /// 값이 이미 들어간 원문을 바꾼다 (데몬의 상태 문구처럼 앱 밖에서 만든 문장).
    /// 값 안에도 번역할 문구가 있을 수 있어 함께 바꾼다.
    func translate(_ sentence: String) -> String {
        if table.isEmpty { return sentence }
        if let hit = table[sentence] { return hit }
        guard sentence.unicodeScalars.contains(where: { (0xAC00...0xD7A3).contains($0.value) }) else { return sentence }
        let all = NSRange(sentence.startIndex..., in: sentence)
        for p in patterns {
            guard let m = p.regex.firstMatch(in: sentence, range: all) else { continue }
            let values = (1..<m.numberOfRanges).map { i in
                Range(m.range(at: i), in: sentence).map { translate(String(sentence[$0])) } ?? ""
            }
            return Self.fill(p.value, values)
        }
        return sentence
    }

    /// `{1}` 자리에 값을 넣는다. 넣은 값 안의 `{1}`은 다시 바꾸지 않는다.
    static func fill(_ template: String, _ values: [String]) -> String {
        guard !values.isEmpty else { return template }
        var out = "", rest = Substring(template)
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            let after = rest.index(after: open)
            if let close = rest[after...].firstIndex(of: "}"), let n = Int(rest[after..<close]), values.indices.contains(n - 1) {
                out += values[n - 1]
                rest = rest[rest.index(after: close)...]
            } else {
                out += "{"
                rest = rest[after...]
            }
        }
        return out + rest
    }

    private static func rank(_ key: String) -> (Int, Int, String) {
        let fixed = key.replacingOccurrences(of: #"\{\d+\}"#, with: "", options: .regularExpression).count
        return (key.hasPrefix("{") ? 0 : 1, fixed, key)
    }

    /// 원문의 값 자리는 항상 {1}, {2} … 순서로 나온다.
    private static func regex(_ key: String) -> NSRegularExpression? {
        let escaped = NSRegularExpression.escapedPattern(for: key)
            .replacingOccurrences(of: #"\\\{\d+\\?\}"#, with: "(.+?)", options: .regularExpression)
        return try? NSRegularExpression(pattern: "^" + escaped + "$", options: .dotMatchesLineSeparators)
    }
}
