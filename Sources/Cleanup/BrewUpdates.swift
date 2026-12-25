import Foundation

/// Homebrew로 설치한 앱(cask)의 새 버전 확인
struct AppUpdate: Identifiable, Equatable, Sendable {
    var id: String { name }
    var name: String
    var installed: String
    var latest: String
    /// brew pin으로 버전을 고정한 앱은 업데이트하지 않는다.
    var pinned: Bool
}

enum BrewUpdates {
    enum Failure: Error, Equatable {
        case notInstalled, unreadable, nothingSelected, timedOut
        case command(String)

        var message: String {
            switch self {
            case .notInstalled: return "Homebrew를 찾지 못했습니다. Homebrew로 설치한 앱만 확인할 수 있습니다."
            case .unreadable: return "Homebrew의 응답을 읽지 못했습니다."
            case .nothingSelected: return "업데이트할 앱을 선택해 주세요."
            case .timedOut: return "Homebrew가 제시간에 끝나지 않아 중단했습니다."
            case .command(let text): return text
            }
        }
    }

    static let environment = ["HOMEBREW_NO_ANALYTICS": "1", "HOMEBREW_NO_ENV_HINTS": "1", "HOMEBREW_NO_COLOR": "1",
                              "HOMEBREW_NO_ASK": "1"]

    static func brewPath(isExecutable: (String) -> Bool = FileManager.default.isExecutableFile(atPath:)) -> String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first(where: isExecutable)
    }

    static func parse(_ json: String) throws -> [AppUpdate] {
        guard let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let casks = root["casks"] as? [[String: Any]] else { throw Failure.unreadable }
        return try casks.map { cask in
            guard let name = cask["name"] as? String, isValidName(name),
                  let latest = cask["current_version"] as? String else { throw Failure.unreadable }
            // Homebrew 버전에 따라 배열이거나 문자열 하나다.
            let installed = (cask["installed_versions"] as? [String])?.joined(separator: ", ")
                ?? cask["installed_versions"] as? String ?? "?"
            return AppUpdate(name: name, installed: installed, latest: latest, pinned: cask["pinned"] as? Bool ?? false)
        }
        .sorted { $0.name < $1.name }
    }

    /// 명령 인자로 넘기기 전에 이름을 확인한다. "-"로 시작하면 옵션으로 읽힐 수 있어 받지 않는다.
    static func isValidName(_ name: String) -> Bool {
        name.range(of: #"^[a-z0-9][a-z0-9+\-.@_/]*\z"#, options: .regularExpression) != nil
    }

    static func upgradeArguments(_ names: [String]) throws -> [String] {
        guard !names.isEmpty else { throw Failure.nothingSelected }
        guard names.allSatisfy(isValidName) else { throw Failure.unreadable }
        return ["upgrade", "--cask", "--"] + names
    }

    static func check(brew: String) async throws -> [AppUpdate] {
        let output = await CommandRunner.run(brew, ["outdated", "--cask", "--json=v2"], environment: environment, timeout: 300)
        return try parse(succeeded(output).out)
    }

    static func upgrade(_ names: [String], brew: String) async throws {
        let output = await CommandRunner.run(brew, try upgradeArguments(names), environment: environment, timeout: 1800)
        _ = try succeeded(output)
    }

    private static func succeeded(_ output: CommandRunner.Output) throws -> CommandRunner.Output {
        if output.timedOut { throw Failure.timedOut }
        guard output.status == 0 else {
            let text = (output.err.isEmpty ? output.out : output.err).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure.command(text.isEmpty ? "Homebrew가 오류(\(output.status))로 끝났습니다." : String(text.suffix(600)))
        }
        return output
    }
}
