import Foundation

/// 예약 정리 설정. 기본은 꺼짐이고, 켜도 처음에는 알림만 보낸다.
struct CleanSchedule: Codable, Equatable, Sendable {
    enum Action: String, Codable, CaseIterable, Sendable { case notify, trash }

    var enabled = false
    var days = 7
    var action: Action = .notify
    /// 이 크기보다 적게 찾으면 아무것도 하지 않음 (MB)
    var minimumMB = 500
    /// 마지막으로 실행한 시각. 켤 때도 기록해, 켜자마자 정리가 시작되지 않게 한다.
    var lastRun: Date?

    var next: Date? {
        enabled ? lastRun?.addingTimeInterval(Double(max(1, days)) * 86_400) : nil
    }

    func isDue(_ now: Date) -> Bool {
        guard enabled, let lastRun, let next else { return false }
        // 시계를 과거로 되돌렸으면 다음 시각이 한없이 멀어질 수 있으므로 실행한다.
        return now >= next || lastRun > now.addingTimeInterval(86_400)
    }

    /// 지켜보는 사람이 없을 때 옮겨도 되는 분류. 창 복원 데이터, 메일 첨부, 설치 파일은 직접 고를 때만 정리한다.
    static let categories: Set<String> = ["caches", "logs", "xcode"]

    /// 실행 중인 앱의 캐시인지. 번들 ID가 같거나 그 앱의 도우미(com.example.app.helper)면 건너뛴다.
    /// 회사나 앱 이름으로 된 폴더(Google, Firefox, JetBrains)도 번들 ID에 그 이름이 있으면 건너뛴다.
    static func isInUse(_ name: String, running: Set<String>) -> Bool {
        let name = name.lowercased()
        return running.contains { id in
            let id = id.lowercased()
            return name == id || name.hasPrefix(id + ".") || id.split(separator: ".").dropFirst().contains { $0 == name }
        }
    }
}
