import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UpdateNotice.shared.start()
        if FirstRun.needsWelcome { WelcomeWindow.shared.show() }
    }

    /// 메뉴바 아이콘이 노치나 다른 아이콘에 가려져도, 앱을 다시 열면 대시보드가 나오게 함
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if FirstRun.needsWelcome { WelcomeWindow.shared.show() } else { DashboardWindow.shared.show(model: AppModel.shared) }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// 처음 설치한 사용자에게는 묻기 전까지 아무 기능도 켜지 않고, 쓰던 사용자의 설정은 그대로 둔다.
enum FirstRun {
    private static let version = "defaultsVersion"
    private static let welcomed = "welcomeDone"

    static var needsWelcome: Bool { !UserDefaults.standard.bool(forKey: welcomed) }
    static func finish() { UserDefaults.standard.set(true, forKey: welcomed) }

    /// 다른 설정을 읽기 전에 한 번 부름
    static func prepare() {
        let d = UserDefaults.standard
        guard d.object(forKey: version) == nil else { return }
        d.set(2, forKey: version)
        // 1.3.2까지는 첫 실행 때 이 값을 남겼음. 그때의 기본값이 새 기본값으로 바뀌지 않게 적어 둠.
        guard d.bool(forKey: "didSetupLoginItem") else { return }
        for key in ["bar.mem", "bar.disk", "bar.net", "display.sync"] where d.object(forKey: key) == nil { d.set(true, forKey: key) }
        finish()
    }
}

// MARK: - 첫 실행 안내

@MainActor
final class WelcomeWindow: NSObject, NSWindowDelegate {
    static let shared = WelcomeWindow()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: WelcomeView(model: AppModel.shared)))
            w.title = L("Corewise 시작하기")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }
}

struct WelcomeView: View {
    @ObservedObject var model: AppModel
    @State private var smartFan = true
    @State private var loginItem = true
    @State private var chargeLimit = false
    @State private var displaySync = false
    @State private var checkUpdates = true

    private var canControl: Bool { Machine.smcWritesAllowed }
    private var wantsDaemon: Bool { (hasFans && smartFan) || (hasBattery && chargeLimit) }
    private var hasFans: Bool { canControl && !model.fans.isEmpty }
    private var hasBattery: Bool { canControl && model.battery.present }
    private var needsInstall: Bool { wantsDaemon && model.daemonInstallState != .installed }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Corewise를 시작합니다")).font(.title2.weight(.semibold))
                    Text(L("쓸 기능을 고르세요. 나중에 대시보드에서 언제든 바꿀 수 있습니다.")).foregroundStyle(.secondary)
                }
            }
            if hasFans {
                option($smartFan, L("스마트 팬"), L("한가할 때는 조용히, 부하가 오르면 미리 식힙니다. 끄면 macOS가 팬을 제어합니다."))
            }
            if hasBattery {
                option($chargeLimit, L("충전 한도 80%"), L("배터리 수명을 위해 80%에서 충전을 멈춥니다. 배터리가 40°C를 넘으면 충전을 잠시 멈춥니다."))
            }
            option($loginItem, L("로그인할 때 자동 실행"), L("Mac을 켜면 메뉴바에 바로 나타납니다."))
            option($displaySync, L("외부 모니터 밝기 맞추기"), L("외부 모니터 밝기를 내장 디스플레이에 맞춥니다."))
            option($checkUpdates, L("새 버전 알림"), L("하루에 한 번 GitHub에서 새 버전이 있는지 확인합니다. 자동으로 설치하지는 않습니다."))
            if !canControl {
                Text(L("이 Mac(Apple Silicon)에서는 팬·충전 제어가 아직 실험 단계라 꺼져 있습니다.")).font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                if needsInstall {
                    Text(L("팬·충전 제어를 설치하려면 관리자 암호가 필요합니다.")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("모두 건너뛰기")) { FirstRun.finish(); WelcomeWindow.shared.close() }
                Button(needsInstall ? L("설치하고 시작") : L("시작")) { apply() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 520)
        .onAppear { DispatchQueue.main.async { model.refresh() } }
    }

    private func option(_ value: Binding<Bool>, _ title: String, _ detail: String) -> some View {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func apply() {
        let install = needsInstall
        var c = model.config
        if hasFans { c.mode = smartFan ? .smart : .system }
        if hasBattery {
            c.battery.limitEnabled = chargeLimit
            c.battery.heatProtection = chargeLimit
            if chargeLimit { c.battery.limit = 80 }
        }
        model.config = c
        if loginItem != model.launchAtLogin { model.setLaunchAtLogin(loginItem) }
        DisplayManager.shared.syncEnabled = displaySync
        UpdateNotice.shared.enabled = checkUpdates
        FirstRun.finish()
        WelcomeWindow.shared.close()
        if install { model.installDaemon() }
    }
}

// MARK: - 새 버전 알림

/// 하루에 한 번 GitHub Releases를 확인해 새 버전이 있으면 알린다. 내려받거나 설치하지는 않는다.
@MainActor
final class UpdateNotice: ObservableObject {
    static let shared = UpdateNotice()
    private enum Key { static let enabled = "update.check", last = "update.lastCheck", version = "update.version", page = "update.page" }

    static let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    @Published var enabled = UserDefaults.standard.object(forKey: Key.enabled) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(enabled, forKey: Key.enabled)
            if enabled, oldValue != enabled { Task { await checkIfDue() } }
        }
    }
    @Published private(set) var release: Release?
    @Published private(set) var status: String?
    @Published private(set) var checking = false
    private var timer: Timer?

    private init() {
        let d = UserDefaults.standard
        // 지난번에 찾은 새 버전은 다시 켜도 보여 주되, 이미 설치했으면 지움
        if let v = d.string(forKey: Key.version), let page = d.url(forKey: Key.page), ReleaseCheck.isNewer(v, than: Self.current) {
            release = Release(version: v, page: page)
        }
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in await UpdateNotice.shared.checkIfDue() }
        }
        Task { await checkIfDue() }
    }

    private func checkIfDue() async {
        // 첫 실행 안내에서 고르기 전에는 인터넷에 연결하지 않음
        guard enabled, !FirstRun.needsWelcome else { return }
        let last = UserDefaults.standard.object(forKey: Key.last) as? Date ?? .distantPast
        guard abs(Date().timeIntervalSince(last)) >= 86_400 else { return }
        await check()
    }

    func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        var request = URLRequest(url: ReleaseCheck.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            release = try ReleaseCheck.newest(in: data, current: Self.current)
            let d = UserDefaults.standard
            d.set(Date(), forKey: Key.last)
            d.set(release?.version, forKey: Key.version)
            d.set(release?.page, forKey: Key.page)
            status = release == nil ? L("최신 버전을 쓰고 있습니다.") : nil
        } catch {
            status = L("새 버전을 확인하지 못했습니다. 인터넷 연결을 확인해 주세요.")
        }
    }
}

/// 메뉴바 창에 새 버전이 있을 때만 보이는 한 줄
struct UpdateRow: View {
    @ObservedObject private var update = UpdateNotice.shared
    var body: some View {
        if update.enabled, let r = update.release {
            HStack(spacing: 6) {
                Label(L("Corewise \(r.version) 버전이 나왔습니다."), systemImage: "arrow.down.circle.fill").font(.caption)
                Spacer()
                Button(L("받기")) { NSWorkspace.shared.open(r.page) }.controlSize(.small)
            }
        }
    }
}

struct UpdateCard: View {
    @ObservedObject private var update = UpdateNotice.shared
    var body: some View {
        Card(title: L("새 버전")) {
            Row(label: L("지금 버전"), value: UpdateNotice.current)
            Toggle(L("하루에 한 번 새 버전 확인"), isOn: $update.enabled)
            HStack {
                Button(L("지금 확인")) { Task { await update.check() } }.disabled(update.checking)
                if update.checking { ProgressView().controlSize(.small) }
                if let r = update.release {
                    Text(L("\(r.version) 버전이 나왔습니다."))
                    Button(L("받기")) { NSWorkspace.shared.open(r.page) }
                } else if let s = update.status {
                    Text(s).foregroundStyle(.secondary)
                }
            }
            Text(L("GitHub의 Corewise 배포 목록만 읽으며, 자동으로 내려받거나 설치하지 않습니다.")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct UninstallCard: View {
    @ObservedObject var model: AppModel
    @State private var confirm = false
    var body: some View {
        Card(title: L("Corewise 제거")) {
            Text(L("앱을 휴지통에 버리면 팬·충전 제어 데몬이 남습니다. 아래 버튼을 누르면 앱과 데몬을 함께 제거하고 팬·충전·터보를 macOS 기본값으로 되돌립니다."))
                .font(.caption).foregroundStyle(.secondary)
            Button(L("Corewise 제거…"), role: .destructive) { confirm = true }
                .confirmationDialog(L("Corewise를 제거할까요?"), isPresented: $confirm) {
                    Button(L("제거"), role: .destructive) { model.uninstallCorewise() }
                } message: { Text(L("관리자 암호가 필요합니다. 설정 파일은 남겨 두므로 다시 설치하면 그대로 이어서 쓸 수 있습니다.")) }
            if let e = model.uninstallError { Text(L("제거하지 못했습니다: \(e)")).font(.caption).foregroundStyle(.red) }
        }
    }
}
