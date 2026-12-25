import Foundation

/// 앱 화면 언어. macOS가 Mac의 언어 순서(또는 시스템 설정에서 Corewise에만 지정한 언어)와 앱 안의 `*.lproj`를 비교해 고른다.
/// 원문은 한국어라 한국어 화면은 번역 표를 쓰지 않고, 한국어도 영어도 아닌 Mac에서는 영어로 나온다.
enum AppLanguage {
    static let code = Bundle.main.preferredLocalizations.first ?? "ko"

    static let translation: Translation = {
        guard code != "ko",
              let url = Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: code),
              let data = try? Data(contentsOf: url),
              let table = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: String]
        else { return Translation() }
        return Translation(table: table)
    }()

    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: String] = [:]

    /// 같은 문장을 2초마다 다시 바꾸지 않도록 기억해 둔다.
    static func translate(_ sentence: String) -> String {
        if translation.table.isEmpty { return sentence }
        lock.lock()
        defer { lock.unlock() }
        if let hit = known[sentence] { return hit }
        if known.count > 500 { known.removeAll() }
        let made = translation.translate(sentence)
        known[sentence] = made
        return made
    }
}

/// `L("파일 \(n)개 확인")`의 문구. 끼워 넣은 값을 `{1}`, `{2}` …로 바꾼 원문("파일 {1}개 확인")이 번역 표의 키가 된다.
struct LocalizedText: ExpressibleByStringInterpolation {
    var key: String
    var values: [String] = []

    init(stringLiteral value: String) { key = value }
    init(stringInterpolation: StringInterpolation) { key = stringInterpolation.key; values = stringInterpolation.values }

    struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var values: [String] = []

        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ literal: String) { key += literal }
        mutating func appendInterpolation<T>(_ value: T) {
            values.append(String(describing: value))
            key += "{\(values.count)}"
        }
    }
}

/// 앱에 적은 문구를 화면 언어로 바꾼다. 번역은 `Resources/en.lproj/Localizable.strings`에 넣고,
/// 빠진 것은 `scripts/check-localization.py`로 찾는다.
func L(_ text: LocalizedText) -> String { AppLanguage.translation.text(text.key, text.values) }

/// 실행 중에 정해지는 원문(모드 이름, 센서 이름, 데몬의 상태 문구 등)을 화면 언어로 바꾼다.
func T(_ sentence: String) -> String { AppLanguage.translate(sentence) }
