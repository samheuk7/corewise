import Foundation

/// 파일 이름이나 실행 정보만 보고 어느 앱의 것인지, 남은 항목인지 판단하는 규칙
enum AppFiles {
    /// name이 이 번들 ID의 파일인지. "com.example.App", "com.example.App.plist", "TEAMID.com.example.App" 등
    static func matches(_ name: String, id: String) -> Bool {
        let name = name.lowercased(), id = id.lowercased()
        return name == id || name.hasPrefix(id + ".") || name.hasSuffix("." + id)
    }

    /// 이 앱의 파일인지. 이름이 더 구체적으로 맞는 다른 앱이 설치되어 있으면 그 앱의 파일로 본다.
    /// (com.google.Chrome을 지울 때 com.google.Chrome.canary의 데이터가 함께 지워지는 일을 막음)
    static func belongs(_ name: String, to id: String, installed: [String]) -> Bool {
        matches(name, id: id) && !installed.contains { $0.count > id.count && matches(name, id: $0) }
    }

    /// 같은 번들 ID의 앱이 다른 위치에도 있는지. 있으면 설정과 데이터를 함께 쓰므로 지우면 안 된다.
    static func hasOtherCopy(id: String, path: String, installed: [(id: String, path: String)]) -> Bool {
        installed.contains { $0.id.lowercased() == id.lowercased() && $0.path != path }
    }

    /// 여러 개발자가 함께 쓰는 번들 ID 앞부분. 같다고 해서 같은 회사 앱은 아니다.
    static let sharedVendors: Set<String> = ["com.github", "io.github", "com.gitlab", "io.gitlab", "org.sourceforge", "net.sourceforge"]

    private static let shells: Set<String> = ["/bin/sh", "/bin/bash", "/bin/zsh"]
    static let wrappers: Set<String> = shells.union(["/usr/bin/open", "/usr/bin/env", "/usr/bin/python3"])

    /// 자동 실행 항목이 가리키는 파일이 모두 사라졌는지. 확실하지 않으면 false.
    static func isAbandoned(program: String?, arguments: [String], isGone: (String) -> Bool = isGone) -> Bool {
        guard let command = program ?? arguments.first, command.hasPrefix("/") else { return false }
        // sh -c "명령"의 문자열은 파일 경로가 아니므로 셸이 남아 있으면 판단하지 않는다.
        if shells.contains(command), !isGone(command),
           arguments.dropFirst().contains(where: { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains("c") }) { return false }
        let paths = ([program].compactMap { $0 } + arguments).filter { $0.hasPrefix("/") }
        let real = paths.filter { !wrappers.contains($0) }
        return (real.isEmpty ? [command] : real).allSatisfy(isGone)
    }

    /// 파일이 없는 것이 확실할 때만 true. 권한이 없어 볼 수 없거나 연결하지 않은 외장 디스크에 있으면 false.
    static func isGone(_ path: String) -> Bool {
        var info = stat()
        guard stat(path, &info) != 0, errno == ENOENT || errno == ENOTDIR else { return false }
        return !path.hasPrefix("/Volumes/")
    }
}
