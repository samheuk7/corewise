import Foundation
import UserNotifications

/// 인터넷 감시: 10초마다 연결을 확인하고 끊긴 구간과 시간을 기록한다.
/// 앱에서만 일반 권한으로 동작하며 제어 데몬과는 관계없다. 기본값은 꺼짐.
@MainActor
final class InternetMonitor: ObservableObject {
    static let shared = InternetMonitor()

    enum Key {
        static let enabled = "internet.enabled"
        static let carrier = "internet.carrier"
        static let planMbps = "internet.planMbps"
        static let routerIsFromCarrier = "internet.routerIsFromCarrier"
    }

    @Published private(set) var isEnabled = UserDefaults.standard.bool(forKey: Key.enabled)
    @Published private(set) var latest: Sample?
    @Published private(set) var diagnosis: Diagnosis?
    @Published private(set) var current: Incident?
    @Published private(set) var history: [Incident] = []
    @Published private(set) var silentGateways: Set<String> = []
    @Published private(set) var saveFailed = false

    private static let interval: TimeInterval = 10
    private let notifier = InternetNotifier()
    private let sampler = Sampler()
    private let store: IncidentStore
    private var tracker = IncidentTracker(interval: InternetMonitor.interval)
    private var baseline = Baseline()
    private var saves = IncidentSaveThrottle()
    private var task: Task<Void, Never>?
    private var activity: NSObjectProtocol?

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = IncidentStore(fileURL: support.appendingPathComponent("Corewise/incidents.jsonl"))
        restoreHistory()
    }

    // MARK: 켜고 끄기

    func startIfEnabled() {
        if isEnabled { start() }
    }

    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Key.enabled)
        isEnabled = on
        if on {
            notifier.requestPermission()
            start()
        } else {
            stop()
        }
    }

    private func start() {
        guard task == nil else { return }
        // App Nap으로 점검이 늦어지지 않게 한다. Mac의 잠자기는 막지 않는다.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: L("인터넷 연결 감시"))
        task = Task { [weak self] in
            while Task.isCancelled == false {
                guard let monitor = self else { return }
                let started = Date()
                await monitor.check()
                let rest = InternetMonitor.interval - Date().timeIntervalSince(started)
                if rest > 0 { try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000)) }
            }
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        if var incident = current {
            incident.isOpen = false
            record(incident)
        }
        current = nil
        latest = nil
        diagnosis = nil
        silentGateways = []
        baseline = Baseline()
        tracker = IncidentTracker(interval: Self.interval)
    }

    // MARK: 화면에 쓰는 값

    var title: String {
        if let current { return T(current.cause.alertTitle) }
        switch diagnosis {
        case .none: return L("점검 중")
        case .some(.normal): return L("인터넷 정상")
        case .some: return L("연결 확인 중")
        }
    }

    var symbol: String {
        if let current { return current.cause.affectsInternet ? "exclamationmark.triangle.fill" : "exclamationmark.circle" }
        return diagnosis == .normal ? "checkmark.circle" : "circle.dotted"
    }

    var monthTotal: (count: Int, duration: TimeInterval) {
        IncidentStore.total(history.filter { $0.cause.affectsInternet }, inMonthOf: Date(), calendar: .current)
    }

    // MARK: 점검과 기록

    private func check() async {
        let measured = await sampler.sample()
        guard Task.isCancelled == false else { return }   // 점검하는 사이에 껐다면 결과를 버림
        let sample = baseline.apply(measured)
        let result = Diagnoser.diagnose(sample, silentGateways: baseline.silentGateways)
        latest = sample
        diagnosis = result
        silentGateways = baseline.silentGateways

        switch tracker.ingest(result, at: sample.date) {
        case .none:
            break
        case .some(.started(let incident)):
            current = incident
            record(incident)
            notifier.started(incident)
        case .some(.updated(let incident)):
            current = incident
            record(incident)
        case .some(.recovered(let incident)):
            current = nil
            record(incident)
            notifier.recovered(incident)
        }
    }

    private func record(_ incident: Incident) {
        if let index = history.firstIndex(where: { $0.id == incident.id }) {
            history[index] = incident
        } else {
            history.append(incident)
        }
        guard saves.shouldSave(incident) else { return }
        do {
            try store.save(incident)
            // 같은 장애를 여러 번 적은 줄을 한 줄로 줄인다.
            if !incident.isOpen { try store.prune(before: Self.oldest) }
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }

    private static var oldest: Date { Date().addingTimeInterval(-90 * 86_400) }

    /// 90일이 지난 기록을 지우고, 장애 중에 앱이 꺼졌다면 마지막 기록 시각으로 닫는다.
    private func restoreHistory() {
        try? store.prune(before: Self.oldest)
        history = store.load()
        for index in history.indices where history[index].isOpen {
            history[index].isOpen = false
            try? store.save(history[index])
        }
    }
}

final class InternetNotifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func started(_ incident: Incident) {
        guard shouldNotify(incident) else { return }
        send(title: T(incident.cause.alertTitle), body: T(incident.cause.advice))
    }

    func recovered(_ incident: Incident) {
        guard shouldNotify(incident) else { return }
        let duration = T(ReportBuilder.durationText(incident.duration))
        send(title: T(incident.cause.recoveryTitle), body: L("끊긴 시간 \(duration) · 원인: \(T(incident.cause.label))"))
    }

    /// 와이파이를 직접 끄거나 외출한 경우가 많아, 연결이 전혀 없을 때는 알리지 않는다.
    private func shouldNotify(_ incident: Incident) -> Bool { incident.cause != .offline }

    private func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
