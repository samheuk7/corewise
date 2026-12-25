import Foundation

/// 메뉴바 창에 보여 줄 제어 데몬 안내.
/// 재부팅이나 잠자기 직후에는 설치된 데몬이 상태를 다시 쓰기까지 잠깐 걸린다. 그동안 "다시 설치"를 권하면
/// 멀쩡한 데몬을 매번 다시 설치하게 되므로, 일정 시간 이상 응답이 없을 때만 권한다.
enum DaemonNotice: Equatable {
    case none
    case install      // 설치돼 있지 않음
    case waiting      // 설치돼 있고, 시작을 기다리는 중
    case reinstall    // 설치돼 있지만 오래 응답이 없음
    case blocked      // macOS 설정에서 백그라운드 실행이 꺼져 있음 (재부팅하면 시작되지 않고, 다시 설치해도 풀리지 않음)
    case update       // 실행 중이지만 앱에 든 데몬과 다름

    /// 설치된 데몬이 이 시간(초) 넘게 응답하지 않아야 다시 설치를 권함
    static let gracePeriod: TimeInterval = 60

    /// - Parameter silentFor: 앱이 켜져 있는 동안 데몬이 응답하지 않은 시간(초)
    static func decide(installed: Bool, outdated: Bool, blocked: Bool, alive: Bool, silentFor: TimeInterval) -> DaemonNotice {
        guard installed || alive else { return .install }
        if blocked { return .blocked }
        if alive { return outdated ? .update : .none }
        return silentFor < gracePeriod ? .waiting : .reinstall
    }
}
