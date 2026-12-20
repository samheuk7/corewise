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
    var chargingAllowed = true
    var discharging = false
    var heatPaused = false
    var batteryStatus: BatteryControlStatus?
    let chargeMethod = ChargeControl.method
    var appliedTurbo: TurboMode?
    var turboStatus: TurboStatus?

    static func pmset(_ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: out, as: UTF8.self)
    }

    /// 터보 부스트: macOS 저전력 모드가 켜지면 CPU 터보 클럭이 제한됨 (5초마다 상태 확인)
    func turboStep() {
        guard Machine.supportsTurbo else {
            // Apple Silicon에는 터보 부스트가 없어 제어하지 않음. 예전 버전이 저전력 모드를 바꿔 두었으면 한 번만 되돌림.
            if appliedTurbo == nil, config.turbo != .system {
                Controller.releaseTurbo()
                print("Apple Silicon: 터보 제어를 하지 않으므로 저전력 모드를 기본값으로 되돌림")
            }
            appliedTurbo = .system
            turboStatus = nil
            return
        }
        let mode = config.turbo
        if mode != appliedTurbo {
            switch mode {
            case .on: _ = Controller.pmset(["-a", "lowpowermode", "0"])
            case .off: _ = Controller.pmset(["-a", "lowpowermode", "1"])
            case .system:
                // "건드리지 않음"으로 돌아오면 Corewise가 켠 저전력 모드를 되돌림
                if let prev = appliedTurbo, prev != .system { Controller.releaseTurbo() }
            }
            if mode != .system || appliedTurbo != nil { print("터보 모드: \(mode.rawValue)") }
        }
        appliedTurbo = mode
        // pmset -g custom: "Battery Power:" / "AC Power:" 섹션별 lowpowermode 값
        var section = ""
        var st = TurboStatus()
        for line in Controller.pmset(["-g", "custom"]).split(separator: "\n") {
            if line.hasSuffix(":") { section = String(line); continue }
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count == 2, parts[0] == "lowpowermode" else { continue }
            if section.hasPrefix("AC") { st.lowPowerAC = parts[1] == "1" }
            else if section.hasPrefix("Battery") { st.lowPowerBattery = parts[1] == "1" }
        }
        turboStatus = st
    }

    /// Corewise가 바꾼 저전력 모드를 macOS 기본값(꺼짐 = 터보 사용)으로 되돌림
    static func releaseTurbo() {
        _ = pmset(["-a", "lowpowermode", "0"])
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
        if ChargePolicy.shouldWriteDischarge(discharge: discharge, applied: discharging, periodic: periodic) {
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
                print("설정 무시: \(Paths.configDir.path) 권한이 안전하지 않습니다. sudo ./install.sh 를 다시 실행하세요.")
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

    func setManual(_ on: Bool) {
        guard fanCount > 0 else { manualActive = false; return }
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
        if tick % 5 == 1 { batteryStep() }
        if tick % 5 == 3 { turboStep() }
        let sensors = Sensors.readAll()
        let cpu = Sensors.cpuTemp(sensors)
        let gpu = Sensors.gpuTemp(sensors)
        // 온도는 상승엔 빠르게, 하강엔 천천히 반응 (팬 소음 출렁임 방지)
        cpuEMA = cpuHold.update(cpu)   // 잠깐 안 읽히면 몇 초간 마지막 값 유지
        gpuEMA = gpuHold.update(gpu)
        loadEMA += (load.sample() - loadEMA) * 0.3

        let (demand, curveName) = Policy.demand(config: config, cpu: cpuEMA, gpu: gpuEMA, load: loadEMA)
        var message: String?

        if fanCount == 0 {
            message = "팬이 없는 기기입니다 (모니터링만 가능)"
        } else if let demand {
            let fans = Fans.readAll()
            if current.count != fans.count { current = fans.map(\.actual) }
            // 수면 복귀 등으로 SMC가 자동 모드로 돌아갔으면 재설정
            // F*Md가 없는 구형 Intel(FS!)은 수동 여부를 읽을 수 없으므로 30초마다 다시 걸어 둠
            if !manualActive || (tick % 5 == 0 && hasModeKey && fans.contains { !$0.manual })
                || (!hasModeKey && tick % 30 == 0) { setManual(true) }
            for (i, f) in fans.enumerated() {
                // 초당 최대 상승폭 25%, 하강폭 4% (천천히)
                let next = FanRamp.next(current: current[i], demand: demand, min: f.min, max: f.max)
                if abs(next - f.target) >= 30 || tick % 10 == 0 {
                    do { try SMC.shared.write("F\(i)Tg", next) } catch { message = "\(error)" }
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
        if let d = try? JSON.enc.encode(st) { try? d.write(to: Paths.status, options: .atomic) }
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
        ChargeControl.restoreDefaults()
        if let t = controller.appliedTurbo, t != .system { Controller.releaseTurbo() }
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
