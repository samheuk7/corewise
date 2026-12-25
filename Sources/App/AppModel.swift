import AppKit
import Combine
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    // 팬·온도
    @Published var fans: [FanInfo] = []
    @Published var sensors: [SensorReading] = []
    @Published var cpuTemp: Double?
    @Published var gpuTemp: Double?
    @Published var daemon: DaemonStatus?
    @Published var smcError: String?
    // 성능
    @Published var cpu = CPUSnapshot(total: 0, user: 0, system: 0, cores: [])
    @Published var memory = MemorySampler.sample()
    @Published var gpus: [GPUSnapshot] = []
    @Published var disk = DiskSnapshot(total: 0, free: 0, readRate: 0, writeRate: 0)
    @Published var network = NetworkSnapshot(down: 0, up: 0)
    @Published var processes: [ProcessUsage] = []
    @Published var battery = BatteryInfo.none
    @Published var cpuHistory = History()
    @Published var memHistory = History()
    @Published var gpuHistory = History()
    @Published var tempHistory = History()
    @Published var downHistory = History()
    @Published var upHistory = History()
    @Published var readHistory = History()
    @Published var writeHistory = History()
    @Published var fanHistory = History()
    // 설정
    @Published var runningBoostApps: [String] = []
    @Published var config: FanConfig { didSet { if config != oldValue && !revertingConfig { saveConfig() } } }
    /// 설정을 저장하지 못한 이유 (관리자가 아닌 계정 등). 메뉴바 창·대시보드에 표시.
    @Published var configSaveError: String?
    private var revertingConfig = false
    @Published var boostApps: [String] {
        didSet { UserDefaults.standard.set(boostApps, forKey: "boostApps"); refreshBoost() }
    }
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    // 제어 데몬 설치 상태 (앱 안에서 설치/업데이트)
    @Published var daemonInstallState: DaemonInstaller.State = DaemonInstaller.state()
    @Published var daemonBlocked = DaemonInstaller.isBlocked()
    @Published var daemonInstallError: String?
    /// 데몬 응답이 끊긴 시각 (부팅 후 경과 시간 기준, 잠자기 제외). 응답 중이면 nil.
    private var daemonSilentSince: TimeInterval?

    static let defaultBoostApps = [
        "com.apple.dt.Xcode", "com.apple.FinalCut", "com.apple.Compressor", "com.apple.logic10",
        "com.adobe.PremierePro", "com.adobe.AfterEffects", "org.blenderfoundation.blender",
        "com.docker.docker", "fr.handbrake.HandBrake", "com.blackmagic-design.DaVinciResolve",
        "com.unity3d.UnityEditor5.x", "com.epicgames.UnrealEditor",
    ]

    private let cpuSampler = CPUSampler()
    private let diskSampler = DiskSampler()
    private let netSampler = NetworkSampler()
    private let procSampler = ProcessSampler()
    private var timer: Timer?
    private var tick = 0
    private var wsObservers: [NSObjectProtocol] = []

    var daemonAlive: Bool { daemon.map { Date().timeIntervalSince($0.timestamp) < StatusThrottle.aliveWindow } ?? false }
    var daemonNotice: DaemonNotice {
        let silentFor = daemonSilentSince.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0
        return DaemonNotice.decide(installed: daemonInstallState != .notInstalled, outdated: daemonInstallState == .outdated,
                                   blocked: daemonBlocked, alive: daemonAlive, silentFor: silentFor)
    }
    var maxFanRPM: Double? { fans.map(\.actual).max() }

    init() {
        var loaded = FanConfig()
        if let d = try? Data(contentsOf: Paths.config), let c = try? JSON.dec.decode(FanConfig.self, from: d) {
            loaded = c
        }
        // Apple Silicon에는 터보 제어가 없으므로 예전에 저장한 터보 설정은 "건드리지 않음"으로 정리
        if !Machine.supportsTurbo, loaded.turbo != .system { loaded.turbo = .system }
        config = loaded
        boostApps = UserDefaults.standard.stringArray(forKey: "boostApps") ?? Self.defaultBoostApps
        do { try SMC.shared.open() } catch { smcError = "\(error)" }
        saveConfig()
        setupLoginItemOnce()
        refresh()
        refreshBoost()
        DisplayManager.shared.start()
        MenuBarHider.shared.start()
        InternetMonitor.shared.startIfEnabled()
        AutoClean.shared.start()
        wsObservers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DisplayManager.shared.restore() }
        })
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        let nc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            wsObservers.append(nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshBoost() }
            })
        }
    }

    func refresh() {
        tick += 1
        // 메뉴바 창·대시보드가 닫혀 있으면 메뉴바에 보이는 값만 읽음 (프로세스 목록·전체 센서·GPU는 창에서만 보임)
        let full = UIVisibility.anyWindowOpen
        func bar(_ key: String, _ def: Bool) -> Bool { full || (UserDefaults.standard.object(forKey: key) as? Bool ?? def) }
        if bar("bar.fan", true) { fans = Fans.readAll() }
        sensors = full ? Sensors.readAll() : Sensors.read(groups: Sensors.controlGroups)
        cpuTemp = Sensors.cpuTemp(sensors)
        gpuTemp = Sensors.gpuTemp(sensors)
        cpu = cpuSampler.sample()
        memory = MemorySampler.sample()
        if bar("bar.gpu", false) { gpus = GPUSampler.sample() }
        if bar("bar.disk", true) { disk = diskSampler.sample() }
        if bar("bar.net", true) { network = netSampler.sample() }
        if bar("bar.battery", false) || config.battery.topUp { battery = BatteryInfo.read() }
        if full { processes = procSampler.sample() }
        cpuHistory.add(cpu.total); memHistory.add(memory.usedRatio)
        gpuHistory.add(gpus.map(\.utilization).max() ?? 0)
        tempHistory.add(cpuTemp ?? 0); fanHistory.add(maxFanRPM ?? 0)
        downHistory.add(network.down); upHistory.add(network.up)
        readHistory.add(disk.readRate); writeHistory.add(disk.writeRate)
        if let d = try? Data(contentsOf: Paths.status) { daemon = try? JSON.dec.decode(DaemonStatus.self, from: d) }
        if daemonAlive { daemonSilentSince = nil }
        else if daemonSilentSince == nil { daemonSilentSince = ProcessInfo.processInfo.systemUptime }
        // 1회 완충은 전원 분리 또는 완충 시 자동 해제. 앱이 꺼져 있던 동안에는 데몬이 끝내고 알려 줌.
        if config.battery.topUp, battery.present,
           !battery.pluggedIn || ChargePolicy.isFull(percent: battery.percent, fullyCharged: battery.fullyCharged)
            || (daemonAlive && daemon?.battery?.topUpEnded == true) {
            config.battery.topUp = false
        }
    }

    /// macOS 관리자 암호 창을 띄워 앱에 든 데몬을 설치하거나 새 버전으로 바꿈.
    func installDaemon() {
        daemonInstallError = DaemonInstaller.install()
        let wasMissing = daemonInstallState == .notInstalled
        daemonInstallState = DaemonInstaller.state()
        daemonBlocked = DaemonInstaller.isBlocked()
        if wasMissing { daemonSilentSince = nil }   // 방금 설치한 데몬이 시작할 시간을 줌
    }

    /// 메뉴바 창을 열 때마다 확인: 시스템 설정에서 허용을 바꾸고 돌아오면 안내도 바뀌게 함.
    func refreshDaemonBlocked() {
        let blocked = DaemonInstaller.isBlocked()
        if blocked != daemonBlocked { daemonBlocked = blocked }
    }

    func refreshBoost() {
        let set = Set(boostApps)
        runningBoostApps = NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier.map(set.contains) ?? false }
            .compactMap { $0.localizedName }
        let b = !runningBoostApps.isEmpty
        if config.boost != b { config.boost = b }
    }

    func saveConfig() {
        do {
            try FileManager.default.createDirectory(at: Paths.configDir, withIntermediateDirectories: true)
            try JSON.enc.encode(config).write(to: Paths.config, options: .atomic)
            configSaveError = nil
        } catch {
            // 설정 폴더는 관리자 그룹만 쓸 수 있음 (root가 읽는 파일이라). 저장에 실패하면 화면도 저장된 값으로 되돌려,
            // 바뀐 것처럼 보이지만 실제로는 적용되지 않는 일이 없게 함.
            let fm = FileManager.default
            configSaveError = fm.fileExists(atPath: Paths.configDir.path) && !fm.isWritableFile(atPath: Paths.configDir.path)
                ? "이 계정은 관리자가 아니라서 팬·충전·터보 설정을 바꿀 수 없습니다. 관리자 계정으로 로그인해 바꾸세요."
                : "설정을 저장하지 못했습니다: \(error.localizedDescription)"
            if let d = try? Data(contentsOf: Paths.config), let saved = try? JSON.dec.decode(FanConfig.self, from: d), saved != config {
                revertingConfig = true
                config = saved
                revertingConfig = false
            }
        }
    }

    /// 첫 실행 때 한 번만 로그인 항목에 자동 등록 (이후엔 사용자의 설정을 존중)
    private func setupLoginItemOnce() {
        let key = "didSetupLoginItem"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if SMAppService.mainApp.status != .enabled { setLaunchAtLogin(true) }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { NSLog("login item: \(error)") }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func addBoostApp(url: URL) {
        guard let id = Bundle(url: url)?.bundleIdentifier, !boostApps.contains(id) else { return }
        boostApps.append(id)
    }
}

/// Corewise 창(메뉴바 창, 대시보드, 알림 창)이 하나라도 보이는지. 메뉴바 아이콘 자체(NSStatusBarWindow)는 제외.
/// 잘못 판단하더라도 "보임" 쪽이면 예전처럼 전부 읽을 뿐이라 안전하다.
@MainActor
enum UIVisibility {
    static var anyWindowOpen: Bool {
        NSApp.windows.contains { $0.isVisible && !$0.className.contains("StatusBar") }
    }
}
