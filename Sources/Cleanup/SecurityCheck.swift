import Foundation

/// macOS 기본 보안 기능이 켜져 있는지 읽기만 한다. 설정을 바꾸지 않고, 악성 코드를 검사하지도 않는다.
enum SecurityCheck: String, CaseIterable, Identifiable, Sendable {
    case fileVault, firewall, gatekeeper, integrity

    enum State: Equatable, Sendable { case on, off, unknown }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fileVault: return "FileVault 디스크 암호화"
        case .firewall: return "방화벽"
        case .gatekeeper: return "Gatekeeper"
        case .integrity: return "시스템 무결성 보호 (SIP)"
        }
    }

    var command: (path: String, arguments: [String]) {
        switch self {
        case .fileVault: return ("/usr/bin/fdesetup", ["status"])
        case .firewall: return ("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"])
        case .gatekeeper: return ("/usr/sbin/spctl", ["--status"])
        case .integrity: return ("/usr/bin/csrutil", ["status"])
        }
    }

    func detail(_ state: State) -> String {
        switch (self, state) {
        case (_, .unknown): return "상태를 읽지 못했습니다. 시스템 설정에서 직접 확인해 주세요."
        case (.fileVault, .on): return "시동 디스크가 암호화되어 있습니다."
        case (.fileVault, .off): return "Mac을 잃어버리면 다른 사람이 디스크 내용을 읽을 수 있습니다."
        case (.firewall, .on): return "외부에서 들어오는 연결을 걸러 냅니다."
        case (.firewall, .off): return "외부에서 들어오는 연결을 거르지 않습니다. 공용 와이파이를 자주 쓴다면 켜는 것이 좋습니다."
        case (.gatekeeper, .on): return "내려받은 앱을 처음 열 때 확인합니다."
        case (.gatekeeper, .off): return "내려받은 앱을 확인하지 않고 엽니다."
        case (.integrity, .on): return "시스템 파일이 바뀌지 않도록 보호합니다."
        case (.integrity, .off): return "시스템 파일이 보호되지 않습니다. 복구 모드의 터미널에서 csrutil enable로 켤 수 있습니다."
        }
    }

    /// 시스템 설정 화면 주소. SIP는 시스템 설정에서 바꿀 수 없다.
    var settingsURL: String? {
        switch self {
        case .fileVault: return "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?FileVault"
        case .firewall: return "x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall"
        case .gatekeeper: return "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security"
        case .integrity: return nil
        }
    }

    /// 명령이 실패하거나 모르는 문구가 나오면 추측하지 않고 unknown으로 둔다.
    func state(from output: CommandRunner.Output) -> State {
        // spctl은 꺼져 있으면 0이 아닌 값으로 끝나는 버전이 있어 종료 값 대신 문구로 판단한다.
        guard !output.timedOut else { return .unknown }
        let text = (output.out + "\n" + output.err).lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        switch self {
        case .fileVault:
            if has("filevault is on") { return .on }
            if has("filevault is off") { return .off }
        case .firewall:
            // 모든 연결 차단 상태는 "State = 2"로 나온다.
            if has("state = 1", "state = 2") { return .on }
            if has("state = 0") { return .off }
        case .gatekeeper:
            if has("assessments enabled") { return .on }
            if has("assessments disabled") { return .off }
        case .integrity:
            if has("protection status: enabled") { return .on }
            if has("protection status: disabled") { return .off }
        }
        return .unknown
    }

    func read() async -> State {
        state(from: await CommandRunner.run(command.path, command.arguments, timeout: 10))
    }
}
