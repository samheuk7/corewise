import AppKit
import SwiftUI
import UserNotifications

/// 정리에서 뺄 항목 목록. 모든 정리 기능이 함께 쓴다.
@MainActor
final class ExclusionStore: ObservableObject {
    static let shared = ExclusionStore()
    private nonisolated static let key = "clean.excludedPaths"

    @Published private(set) var list = ExclusionStore.load()

    /// 백그라운드 스캔에서도 읽을 수 있게 저장된 값을 바로 읽는다.
    nonisolated static func load() -> Exclusions {
        Exclusions(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    func add(_ path: String) { list.add(path); save() }
    func remove(_ path: String) { list.remove(path); save() }
    private func save() { UserDefaults.standard.set(list.paths, forKey: Self.key) }
}

/// 예약 정리: Corewise가 켜져 있는 동안 정한 간격마다 스캔한다. 기본은 꺼짐.
@MainActor
final class AutoClean: ObservableObject {
    static let shared = AutoClean()
    private static let key = "clean.schedule"
    private static let resultKey = "clean.scheduleResult"

    @Published var schedule: CleanSchedule {
        didSet {
            guard schedule != oldValue, let data = try? JSONEncoder().encode(schedule) else { return }
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
    @Published private(set) var lastResult = UserDefaults.standard.string(forKey: AutoClean.resultKey)
    private var timer: Timer?
    private var running = false

    private init() {
        schedule = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(CleanSchedule.self, from: $0) } ?? CleanSchedule()
        // 1.3.2까지는 1GB를 1024MB로 저장했음
        if schedule.minimumMB == 1024 { schedule.minimumMB = 1000 } else if schedule.minimumMB == 5120 { schedule.minimumMB = 5000 }
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { _ in
            Task { @MainActor in await AutoClean.shared.runIfDue() }
        }
    }

    func setEnabled(_ on: Bool) {
        var new = schedule
        new.enabled = on
        if on {
            new.lastRun = Date()
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        schedule = new
    }

    private func runIfDue() async {
        let cleaner = CleanerState.shared
        guard !running, schedule.isDue(Date()), !cleaner.scanning, !cleaner.cleaning else { return }
        running = true
        defer { running = false }

        let categories = await Task.detached(priority: .utility) { Cleaner.scanJunk(only: CleanSchedule.categories) }.value
        // 스캔하는 사이에 껐다면 그만둔다.
        guard schedule.enabled else { return }
        schedule.lastRun = Date()
        let items = Self.candidates(categories)
        let size = items.reduce(0) { $0 + $1.size }
        guard size >= Int64(schedule.minimumMB) * 1_000_000 else {
            finish(L("정리할 파일이 \(schedule.minimumMB)MB보다 적어 그대로 두었습니다."), notify: false)
            return
        }
        switch schedule.action {
        case .notify:
            finish(L("정리할 수 있는 파일이 \(Fmt.size(Double(size))) 있습니다. 대시보드의 불필요한 파일 정리에서 확인하세요."), notify: true)
        case .trash:
            // 자리에 없을 때 암호 창이 뜨지 않도록 관리자 소유 항목은 건너뛴다.
            let r = await Cleaner.moveToTrash(items.map(\.url), askFinder: false)
            let left = Set(r.failed.map(\.url))
            let moved = items.filter { !left.contains($0.url) }.reduce(0) { $0 + $1.size }
            finish(L("\(r.moved)개 항목(\(Fmt.size(Double(moved))))을 휴지통으로 옮겼습니다.")
                + (r.failed.isEmpty ? "" : L(" \(r.failed.count)개는 옮기지 못했습니다.")) + L(" 휴지통을 비워야 공간이 확보됩니다."), notify: true)
        }
    }

    /// 기본 선택된 항목 중에서 실행 중인 앱의 캐시를 뺀다.
    private static func candidates(_ categories: [CleanCategory]) -> [CleanItem] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let xcodeOpen = running.contains("com.apple.dt.Xcode")
        let xcodeFolder = Cleaner.lib("Developer").path
        return categories.filter { CleanSchedule.categories.contains($0.id) }.flatMap(\.items).filter { item in
            guard item.selected, !CleanSchedule.isInUse(item.url.lastPathComponent, running: running) else { return false }
            return !(xcodeOpen && CleanupScope.isSame(item.url.path, orInside: xcodeFolder))
        }
    }

    private func finish(_ text: String, notify: Bool) {
        lastResult = Date().formatted(date: .abbreviated, time: .shortened) + " · " + text
        UserDefaults.standard.set(lastResult, forKey: Self.resultKey)
        guard notify else { return }
        let content = UNMutableNotificationContent()
        content.title = L("Corewise 예약 정리")
        content.body = text
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "clean.schedule", content: content, trigger: nil))
    }
}

// MARK: - 화면

struct ScheduleCard: View {
    @ObservedObject private var auto = AutoClean.shared

    var body: some View {
        Card(title: L("예약 정리")) {
            Toggle(L("정한 간격마다 자동으로 확인"), isOn: Binding(get: { auto.schedule.enabled }, set: { auto.setEnabled($0) }))
            if auto.schedule.enabled {
                Picker(L("간격"), selection: $auto.schedule.days) {
                    Text(L("매일")).tag(1); Text(L("매주")).tag(7); Text(L("30일마다")).tag(30)
                }
                Picker(L("찾으면"), selection: $auto.schedule.action) {
                    Text(L("알림만 보내기")).tag(CleanSchedule.Action.notify)
                    Text(L("휴지통으로 옮기기")).tag(CleanSchedule.Action.trash)
                }
                Picker(L("최소 크기"), selection: $auto.schedule.minimumMB) {
                    Text("100MB").tag(100); Text("500MB").tag(500); Text("1GB").tag(1000); Text("5GB").tag(5000)
                }
                if let next = auto.schedule.next {
                    Row(label: L("다음 확인"), value: next.formatted(date: .abbreviated, time: .shortened))
                }
            }
            if let last = auto.lastResult { Text(last).font(.callout).foregroundStyle(.secondary) }
            Text(L("Corewise가 켜져 있을 때만 동작합니다. 사용자 캐시, 로그, 개발 도구 캐시만 다루고, 실행 중인 앱의 캐시와 관리자 소유 항목은 건너뜁니다. 휴지통은 자동으로 비우지 않습니다."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ExclusionCard: View {
    @ObservedObject private var store = ExclusionStore.shared

    var body: some View {
        Card(title: L("제외 목록 (\(store.list.paths.count))")) {
            Text(L("여기에 넣은 항목은 불필요한 파일 정리, 예약 정리, 큰 파일, 중복 파일, 비슷한 사진에서 빼고 찾습니다. 앱 제거에는 적용되지 않습니다. 바꾼 뒤에는 다시 스캔해 주세요."))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(store.list.paths, id: \.self) { path in
                HStack {
                    Text(path).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button { store.remove(path) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help(L("목록에서 빼기"))
                        .accessibilityLabel(L("\(path) 목록에서 빼기"))
                }
                .font(.callout)
            }
            Button(L("폴더나 파일 추가…")) {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = true
                panel.allowsMultipleSelection = true
                panel.showsHiddenFiles = true
                if panel.runModal() == .OK { panel.urls.forEach { store.add($0.path) } }
            }
        }
    }
}
