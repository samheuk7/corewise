import Foundation

// corewised — root LaunchDaemon. 설정 파일을 읽어 팬 커브를 적용하고, 종료 시 시스템 자동으로 복구.
setvbuf(stdout, nil, _IOLBF, 0)

let args = CommandLine.arguments
do { try SMC.shared.open() } catch { print("\(error)"); exit(1) }

if args.contains("--probe") {
    let n = Fans.count()
    print(Machine.summary)
    print("팬 \(n)개")
    for i in 0..<n {
        for k in ["Ac", "Mn", "Mx", "Tg", "Md"] {
            let key = "F\(i)\(k)"
            if let (t, b) = SMC.shared.raw(key) {
                print("  \(key) [\(t)] = \(SMC.decode(type: t, bytes: b).map { String(format: "%.1f", $0) } ?? "?")")
            }
        }
    }
    for k in ["FS! ", "Ftst", "BCLM", "CH0B", "CH0C", "CH0I", "CHTE", "CHIE", "CH0J"] { if let (t, b) = SMC.shared.raw(k) { print("  \(k) [\(t)] \(b)") } }
    let b = BatteryInfo.read()
    print("배터리: \(b.present ? "\(b.percent)% 전원=\(b.pluggedIn) 충전중=\(b.charging) 사이클=\(b.cycleCount ?? -1) 건강=\(Int(b.healthPercent ?? 0))%" : "없음"), 제어방식=\(ChargeControl.method.rawValue)")
    print("센서:")
    for r in Sensors.readAll() { print(String(format: "  %@ %-18@ %5.1f°C", r.key, r.name, r.value)) }
    exit(0)
}
if args.contains("--dump") {
    for k in SMC.shared.allKeys() where k.hasPrefix("T") || k.hasPrefix("F") {
        if let (t, b) = SMC.shared.raw(k), let v = SMC.decode(type: t, bytes: b) { print("\(k) [\(t)] \(v)") }
    }
    exit(0)
}

guard getuid() == 0 else { print("corewised는 root로 실행해야 합니다 (sudo 또는 LaunchDaemon)."); exit(1) }

/// Turbo Boost Switcher의 DisableTurboBoost.64bits.kext (MSR 0x1A0 터보 비활성 비트 설정).
/// 올리면 터보 꺼짐, 내리면 터보 켜짐. Apple의 서명 예외 목록에 있어 서명 없이도 로드됨.
enum TurboKext {
    static let bundleID = "com.rugarciap.DisableTurboBoost"
    static let installedPath = Paths.statusDir.appendingPathComponent("DisableTurboBoost.64bits.kext").path
    static var supported: Bool { Machine.supportsTurbo }   // Intel만 (Apple Silicon에는 터보 부스트가 없음)
    static var path: String? {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: installedPath, isDirectory: &isDir) && isDir.boolValue ? installedPath : nil
    }
    static func exists(_ p: String) -> Bool { FileManager.default.isExecutableFile(atPath: p) }

    /// stdout과 stderr를 따로 받음 (kextstat/kextunload 래퍼가 stderr에 "Executing: kmutil ... <번들ID>"를 찍기 때문)
    @discardableResult
    static func run(_ exe: String, _ args: [String]) -> (Int32, String, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let outPipe = Pipe(), errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        do { try p.run() } catch { return (-1, "", "\(error)") }
        let out = outPipe.fileHandleForReading.readDataToEndOfFile()
        let err = errPipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self))
    }

    /// IOKit의 KextManagerCopyLoadedKextInfo: 프로세스를 띄우지 않고 로드 여부를 바로 확인 (kmutil은 무거움)
    private typealias CopyLoadedKextInfo = @convention(c) (CFArray?, CFArray?) -> Unmanaged<CFDictionary>?
    private static let copyLoadedKextInfo: CopyLoadedKextInfo? = {
        guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let s = dlsym(h, "KextManagerCopyLoadedKextInfo") else { return nil }
        return unsafeBitCast(s, to: CopyLoadedKextInfo.self)
    }()

    /// 터보 kext가 올라가 있는지. 5초마다 부르므로 IOKit으로 확인하고, 안 될 때만 kmutil/kextstat을 실행.
    static func isLoaded() -> Bool {
        if let f = copyLoadedKextInfo, let info = f([bundleID] as CFArray, nil)?.takeRetainedValue() {
            return CFDictionaryGetCount(info) > 0
        }
        return isLoadedByTool()
    }

    /// 실제로 로드된 kext 목록 줄에 번들 ID가 있는지만 봄 ("Executing:" 안내 줄은 제외)
    static func isLoadedByTool() -> Bool {
        let r = exists("/usr/bin/kmutil")
            ? run("/usr/bin/kmutil", ["showloaded", "--list-only", "--bundle-identifier", bundleID])
            : run("/usr/sbin/kextstat", ["-l", "-b", bundleID])
        return r.1.split(separator: "\n").contains { $0.contains(bundleID) && !$0.contains("Executing") && !$0.contains("kmutil") }
    }
    static func load(_ path: String) -> (Bool, String) {
        let r = exists("/usr/bin/kmutil") ? run("/usr/bin/kmutil", ["load", "-p", path]) : run("/usr/bin/kextutil", [path])
        return (r.0 == 0, r.1 + r.2)
    }
    static func unload() -> (Bool, String) {
        let r = exists("/usr/bin/kmutil") ? run("/usr/bin/kmutil", ["unload", "-b", bundleID]) : run("/sbin/kextunload", ["-b", bundleID])
        return (r.0 == 0, r.1 + r.2)
    }
}

final class Controller {
    let fanCount = Fans.count()
    let hasModeKey: Bool
    let hasTestKey: Bool
    var config = FanConfig()
    var configMTime: Date?
    var manualActive = false
    var cpuEMA: Double?
    var gpuEMA: Double?
    var cpuHold = SensorHold()
    var gpuHold = SensorHold()
    var batterySteps = 0
    var loadEMA = 0.0
    var current: [Double] = []
    let load = CPULoad()
    var tick = 0
    var lastMessage: String?
    var statusThrottle = StatusThrottle()
    var chargingAllowed = true
    var discharging = false
    var heatPaused = false
    var batteryStatus: BatteryControlStatus?
    let chargeMethod = ChargeControl.method
    var appliedTurbo: TurboMode?
    var turboStatus: TurboStatus?

    var turboRetryAfter = Date.distantPast
    var turboFailMessage: String?
    var turboBusy = false
    let turboQueue = DispatchQueue(label: "corewise.turbo")

    /// 터보 부스트: 커널 확장을 올리면 터보 꺼짐, 내리면 터보 켜짐. 저전력 모드는 절대 변경하지 않음.
    /// kmutil은 몇 초 걸리므로 팬 제어 루프(메인 큐)를 막지 않도록 별도 큐에서 실행.
    func turboStep() {
        guard !turboBusy else { return }
        guard TurboKext.supported else {
            appliedTurbo = config.turbo   // 매 틱 다시 부르지 않도록 (5초마다만 확인)
            turboStatus = TurboStatus(available: false, limited: nil, message: "Apple Silicon은 터보 부스트 제어를 지원하지 않습니다")
            return
        }
        guard let path = TurboKext.path else {
            appliedTurbo = config.turbo
            turboStatus = TurboStatus(available: false, limited: nil,
                                      message: "커널 확장이 없습니다. Turbo Boost Switcher를 설치한 뒤 Corewise 메뉴바 창에서 제어 데몬을 다시 설치하세요")
            return
        }
        let mode = config.turbo
        if mode != appliedTurbo { turboRetryAfter = .distantPast; turboFailMessage = nil }
        appliedTurbo = mode
        let want = mode.wantsTurboOff   // true = 터보 끄기(kext 로드), nil = 건드리지 않음
        let retryOK = Date() >= turboRetryAfter
        turboBusy = true
        turboQueue.async {
            var loaded = TurboKext.isLoaded()
            var failed: String?
            var success = false
            if let want, want != loaded, retryOK {
                let (ok, out) = want ? TurboKext.load(path) : TurboKext.unload()
                loaded = TurboKext.isLoaded()
                if loaded == want {
                    success = true
                    print("터보 \(want ? "끔" : "켬")")
                } else {
                    failed = want
                        ? "커널 확장을 올리지 못했습니다. 시스템 설정 > 개인정보 보호 및 보안의 허용 요청을 확인하세요 (로그: /Library/Logs/corewised.log)"
                        : "커널 확장을 내리지 못했습니다 (로그: /Library/Logs/corewised.log)"
                    print("터보 전환 실패(ok=\(ok)): \(out.trimmingCharacters(in: .whitespacesAndNewlines).suffix(400))")
                }
            }
            DispatchQueue.main.async {
                self.turboBusy = false
                if success { self.turboFailMessage = nil }
                if let failed {
                    self.turboRetryAfter = Date().addingTimeInterval(60)
                    self.turboFailMessage = failed
                }
                self.turboStatus = TurboStatus(available: true, limited: loaded, message: self.turboFailMessage)
                // 처리하는 동안 설정이 또 바뀌었으면 바로 다시 적용
                if self.config.turbo != self.appliedTurbo { self.turboStep() }
            }
        }
    }

    /// 과충전 방지 + 최적화 충전 (5초마다)
    func batteryStep() {
        let b = BatteryInfo.read()
        let cfg = config.battery
        guard b.present, chargeMethod != .none else {
            batteryStatus = BatteryControlStatus(method: chargeMethod.rawValue, chargingAllowed: true, discharging: false,
                                                 reason: b.present ? "이 Mac은 충전 제어 미지원" : "배터리 없음")
            return
        }
        guard writesAllowed else {
            batteryStatus = BatteryControlStatus(method: chargeMethod.rawValue, chargingAllowed: true, discharging: false,
                                                 reason: Controller.appleSiliconNotice)
            return
        }
        let decision = ChargePolicy.decide(percent: b.percent, pluggedIn: b.pluggedIn, temperature: b.temperature,
                                           config: cfg, chargingAllowed: chargingAllowed, heatPaused: heatPaused,
                                           canDischarge: ChargeControl.canDischarge)
        heatPaused = decision.heatPaused
        let allow = decision.allow, discharge = decision.discharge
        var reason = decision.reason
        batterySteps += 1
        let periodic = batterySteps % 12 == 0   // 약 1분마다 다시 확인
        if ChargePolicy.shouldWriteCharging(allow: allow, applied: chargingAllowed, charging: b.charging,
                                            firstRun: batterySteps == 1, periodic: periodic) {
            if !allow && !chargingAllowed && b.charging { print("충전 차단이 풀려 있어 다시 적용 (잠자기 복귀 등)") }
            do { try ChargeControl.setCharging(allow, bclmLimit: cfg.limit); chargingAllowed = allow }
            catch { reason = "충전 제어 실패: \(error)" }
        }
        if ChargePolicy.shouldWriteDischarge(discharge: discharge, applied: discharging, firstRun: batterySteps == 1, periodic: periodic) {
            do { try ChargeControl.setDischarge(discharge); discharging = discharge }
            catch { reason = "방전 제어 실패: \(error)" }
        }
        batteryStatus = BatteryControlStatus(method: chargeMethod.rawValue, chargingAllowed: chargingAllowed,
                                             discharging: discharging, reason: reason,
                                             canDischarge: ChargeControl.canDischarge)
    }

    init() {
        hasModeKey = SMC.shared.exists("F0Md")
        hasTestKey = Machine.isAppleSilicon && SMC.shared.exists("Ftst")
        try? FileManager.default.createDirectory(at: Paths.statusDir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o755])
        print("corewised 시작: \(Machine.summary), 팬 \(fanCount)개, 모드키 \(hasModeKey ? "F*Md" : "FS!")\(hasTestKey ? "+Ftst" : "")")
    }

    /// 설정 폴더·파일이 심볼릭 링크가 아니고, 아무나 쓸 수 있는 권한(o+w)이 아닐 때만 믿음
    static func isTrusted(_ path: String, type: FileAttributeType) -> Bool {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path),
              a[.type] as? FileAttributeType == type,
              let perms = a[.posixPermissions] as? Int else { return false }
        return perms & 0o002 == 0
    }
    var warnedUntrusted = false

    func loadConfig() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: Paths.config.path),
              let m = attrs[.modificationDate] as? Date else { return }
        if m == configMTime { return }
        guard Controller.isTrusted(Paths.configDir.path, type: .typeDirectory),
              Controller.isTrusted(Paths.config.path, type: .typeRegular) else {
            if !warnedUntrusted {
                print("설정 무시: \(Paths.configDir.path) 권한이 안전하지 않습니다. Corewise 메뉴바 창에서 제어 데몬을 다시 설치하세요.")
                warnedUntrusted = true
            }
            return
        }
        warnedUntrusted = false
        configMTime = m
        // 사용자 쓰기 가능한 경로이므로 크기 제한 + 디코딩 실패 시 이전 값 유지
        guard let size = attrs[.size] as? Int, size < 4096,
              let d = try? Data(contentsOf: Paths.config),
              let c = try? JSON.dec.decode(FanConfig.self, from: d) else { return }
        if c != config { print("설정 변경: \(c.mode.rawValue) boost=\(c.boost)") }
        config = c
    }

    /// Apple Silicon: 팬·충전 쓰기는 직접 켠 경우에만 (Machine.smcWritesAllowed). 5초마다 다시 확인.
    var writesAllowed = Machine.smcWritesAllowed
    static let appleSiliconNotice = "Apple Silicon 팬·충전 제어는 아직 실험 단계라 꺼져 있습니다 (모니터링만, macOS 자동 제어)"

    func setManual(_ on: Bool) {
        guard fanCount > 0 else { manualActive = false; return }
        // 쓰기가 꺼진 Mac에서는 아무것도 쓰지 않음 (자동 모드로 되돌리는 쓰기도 할 필요 없음)
        guard writesAllowed || manualActive else { manualActive = false; return }
        // Apple Silicon(M1~M3 등)은 Ftst=1로 잠금 해제해야 F*Md 쓰기가 받아들여짐
        if hasTestKey && on { try? SMC.shared.write("Ftst", 1); usleep(200_000) }
        if hasModeKey {
            for i in 0..<fanCount { try? SMC.shared.write("F\(i)Md", on ? 1 : 0) }
        } else if SMC.shared.exists("FS! ") {
            let mask = on ? (1 << fanCount) - 1 : 0
            try? SMC.shared.writeBytes("FS! ", [UInt8(mask >> 8), UInt8(mask & 0xff)])
        }
        if hasTestKey && !on { try? SMC.shared.write("Ftst", 0) }
        manualActive = on
        if !on { current = [] }
    }

    func restoreSystem() {
        if manualActive || tick == 0 { setManual(false) }
    }

    func step() {
        tick += 1
        loadConfig()
        if tick % 5 == 0 {
            let allowed = Machine.smcWritesAllowed
            if allowed != writesAllowed { print("SMC 쓰기 \(allowed ? "켬" : "끔") (Apple Silicon 실험 설정)") }
            if writesAllowed && !allowed {
                // 막아 둔 충전이나 강제 방전이 그대로 남지 않게 되돌림 (팬은 아래에서 자동으로 돌아감)
                ChargeControl.restoreDefaults()
                chargingAllowed = true; discharging = false; heatPaused = false; batterySteps = 0
            }
            writesAllowed = allowed
        }
        if tick % 5 == 1 { batteryStep() }
        // 터보: 설정이 바뀌면 즉시, 아니면 5초마다 상태 확인(배터리/전원 전환 반영)
        if tick % 5 == 3 || config.turbo != appliedTurbo { turboStep() }
        let sensors = Sensors.read(groups: Sensors.controlGroups)   // 팬 제어·긴급 냉각에는 CPU·GPU 온도만 필요
        let cpu = Sensors.cpuTemp(sensors)
        let gpu = Sensors.gpuTemp(sensors)
        // 온도는 상승엔 빠르게, 하강엔 천천히 반응 (팬 소음 출렁임 방지)
        cpuEMA = cpuHold.update(cpu)   // 잠깐 안 읽히면 몇 초간 마지막 값 유지
        gpuEMA = gpuHold.update(gpu)
        loadEMA += (load.sample() - loadEMA) * 0.3

        let (demand, curveName) = Policy.demand(config: config, cpu: cpuEMA, gpu: gpuEMA, load: loadEMA,
                                                 rawCPU: cpu, rawGPU: gpu)
        var message: String?

        if fanCount == 0 {
            message = "팬이 없는 기기입니다 (모니터링만 가능)"
        } else if !writesAllowed {
            message = Controller.appleSiliconNotice
            if manualActive { setManual(false) }
        } else if let demand {
            let fans = Fans.readAll()
            if current.count != fans.count { current = fans.map(\.actual) }
            // 수면 복귀 등으로 SMC가 자동 모드로 돌아갔으면 재설정
            // F*Md가 없는 구형 Intel(FS!)은 수동 여부를 읽을 수 없으므로 30초마다 다시 걸어 둠
            if !manualActive || (tick % 5 == 0 && hasModeKey && fans.contains { !$0.manual })
                || (!hasModeKey && tick % 30 == 0) { setManual(true) }
            // 일부 팬만 읽혔을 때 다른 팬에 쓰지 않도록 SMC 키에는 팬 번호(f.index)를 씀
            for (i, f) in fans.enumerated() {
                // 초당 최대 상승폭 25%, 하강폭 4% (천천히)
                let next = FanRamp.next(current: current[i], demand: demand, min: f.min, max: f.max)
                if abs(next - f.target) >= 30 || tick % 10 == 0 {
                    do { try SMC.shared.write("F\(f.index)Tg", next) } catch { message = "\(error)" }
                }
                current[i] = next
            }
        } else if manualActive {
            setManual(false)
        }

        if message != lastMessage, let message { print(message) }
        lastMessage = message
        let st = DaemonStatus(timestamp: Date(), mode: config.mode, effectiveCurve: curveName, cpuTemp: cpuEMA,
                              gpuTemp: gpuEMA, load: loadEMA, demand: demand, targets: current, message: message, battery: batteryStatus, turbo: turboStatus)
        if statusThrottle.shouldWrite(st), let d = try? JSON.enc.encode(st) { try? d.write(to: Paths.status, options: .atomic) }
    }
}

let controller = Controller()
controller.restoreSystem()

var sources: [DispatchSourceSignal] = []
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    s.setEventHandler {
        print("종료 신호 \(sig): 시스템 자동 제어로 복구")
        controller.setManual(false)
        if controller.writesAllowed { ChargeControl.restoreDefaults() }
        exit(0)
    }
    s.resume()
    sources.append(s)
}
atexit { SMC.shared.open_restore() }

let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now(), repeating: 1.0)
timer.setEventHandler { controller.step() }
timer.resume()
dispatchMain()
