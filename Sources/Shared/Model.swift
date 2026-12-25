import Foundation

enum FanMode: String, Codable, CaseIterable, Identifiable {
    case system, silent, smart, work, performance, custom, max, fixed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "시스템 자동"
        case .silent: return "조용히"
        case .smart: return "스마트"
        case .work: return "작업"
        case .performance: return "고성능"
        case .custom: return "내 커브"
        case .max: return "최대"
        case .fixed: return "고정 속도"
        }
    }
    var detail: String {
        switch self {
        case .system: return "macOS 자동 제어로 돌려줍니다."
        case .silent: return "78°C까지 최소 RPM. 문서·웹 작업용."
        case .smart: return "평소엔 조용히, 부하가 오르거나 지정한 앱이 일할 때 선제 냉각."
        case .work: return "스로틀링 온도 전에 미리 식혀 클럭 유지."
        case .performance: return "온도를 최대한 낮게. 빌드·렌더링·게임."
        case .custom: return "온도마다 팬 출력을 직접 정합니다."
        case .max: return "모든 팬 최대 RPM."
        case .fixed: return "지정한 비율로 고정."
        }
    }
}

/// 사용자가 정한 온도별 팬 출력. 온도는 정해져 있고 출력(0~1)만 바꾼다.
struct CustomCurve: Codable, Equatable {
    static let temps: [Double] = [50, 60, 70, 80, 90]
    var percents: [Double] = [0, 0.15, 0.35, 0.65, 1]

    init() {}
    init(percents: [Double]) { self.percents = Self.sanitized(percents) }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        percents = Self.sanitized(try c.decodeIfPresent([Double].self, forKey: .percents) ?? CustomCurve().percents)
    }

    /// 0~1 안에 두고, 온도가 오르는데 출력이 내려가지 않게 함. 개수가 다르면 기본값을 씀.
    static func sanitized(_ p: [Double]) -> [Double] {
        guard p.count == temps.count, p.allSatisfy(\.isFinite) else { return CustomCurve().percents }
        var top = 0.0
        return p.map { top = Swift.max(top, Swift.min(1, Swift.max(0, $0))); return top }
    }

    /// 한 지점을 바꾸고, 앞뒤 지점을 그에 맞춰 밀어 올리거나 내림
    mutating func set(_ index: Int, _ value: Double) {
        guard percents.indices.contains(index) else { return }
        let v = Swift.min(1, Swift.max(0, value))
        for i in percents.indices {
            if i == index { percents[i] = v }
            else if i < index { percents[i] = Swift.min(percents[i], v) }
            else { percents[i] = Swift.max(percents[i], v) }
        }
    }
}

struct FanConfig: Codable, Equatable {
    var mode: FanMode = .smart
    var fixedPercent: Double = 0.5
    /// 앱이 감지한 '부스트 앱' 실행 여부 (스마트 모드에서 고성능 커브 사용)
    var boost: Bool = false
    var battery = BatteryConfig()
    var turbo: TurboMode = .system
    var custom = CustomCurve()
    /// 마지막으로 실행한 앱의 위치. 앱이 지워졌는지 데몬이 확인할 때 씀.
    var appPath: String?

    init() {}
    /// 아무것도 제어하지 않는 설정: 처음 설치해 아직 고르지 않았거나, 앱이 지워졌을 때
    static let untouched: FanConfig = {
        var c = FanConfig()
        c.mode = .system
        c.battery.limitEnabled = false
        c.battery.heatProtection = false
        return c
    }()
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        mode = try c.decodeIfPresent(FanMode.self, forKey: .mode) ?? .smart
        fixedPercent = try c.decodeIfPresent(Double.self, forKey: .fixedPercent) ?? 0.5
        boost = try c.decodeIfPresent(Bool.self, forKey: .boost) ?? false
        battery = try c.decodeIfPresent(BatteryConfig.self, forKey: .battery) ?? BatteryConfig()
        turbo = try c.decodeIfPresent(TurboMode.self, forKey: .turbo) ?? .system
        custom = try c.decodeIfPresent(CustomCurve.self, forKey: .custom) ?? CustomCurve()
        appPath = try c.decodeIfPresent(String.self, forKey: .appPath)
    }
}

/// 앱이 지워졌는지 판단. 앱을 휴지통에 버리면 root 데몬만 남아 팬과 충전을 계속 제어하므로,
/// 앱이 없는 상태가 이어지면 제어를 macOS에 돌려준다. 업데이트로 잠깐 사라지는 동안에는 기다린다.
struct AppPresence {
    static let gracePeriod: TimeInterval = 600
    private var missingSince: TimeInterval?

    /// `now`: 부팅 후 경과 시간. true면 앱이 없는 것으로 보고 제어를 멈춤.
    mutating func isGone(running: Bool, installed: Bool, now: TimeInterval) -> Bool {
        if running || installed { missingSince = nil; return false }
        let since = missingSince ?? now
        missingSince = since
        return now - since >= Self.gracePeriod
    }

    /// 파일이 없는 것이 확실할 때만 true (권한이 없거나 연결하지 않은 외장 디스크는 있는 것으로 봄)
    static func isMissing(_ path: String) -> Bool {
        var info = stat()
        guard stat(path, &info) != 0, errno == ENOENT || errno == ENOTDIR else { return false }
        return !path.hasPrefix("/Volumes/")
    }
}

/// 터보 부스트 제어 (Intel 전용: DisableTurboBoost 커널 확장으로 CPU MSR 0x1A0의 터보 비트를 끔. 저전력 모드는 건드리지 않음)
enum TurboMode: String, Codable, CaseIterable, Identifiable {
    case system, on, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "건드리지 않음"
        case .on: return "터보 켜기"
        case .off: return "터보 끄기"
        }
    }
    var shortTitle: String {
        switch self {
        case .system: return "자동"
        case .on: return "켜기"
        case .off: return "끄기"
        }
    }

    /// 터보를 꺼 둬야 하는지 (true = 꺼짐, false = 켜짐, nil = 건드리지 않음)
    var wantsTurboOff: Bool? {
        switch self {
        case .system: return nil
        case .on: return false
        case .off: return true
        }
    }

    /// 없어진 값(예: 예전 "offOnBattery")은 오류 대신 "건드리지 않음"으로 읽음.
    /// 오류가 나면 앱이 설정 전체를 기본값으로 덮어쓰기 때문.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = TurboMode(rawValue: raw) ?? .system
    }
}

struct TurboStatus: Codable {
    /// 커널 확장을 쓸 수 있는지 (Intel + kext 설치됨)
    var available: Bool?
    /// true = 터보 꺼짐(제한), false = 터보 사용
    var limited: Bool?
    var message: String?
}

struct BatteryConfig: Codable, Equatable {
    /// 과충전 방지: 충전 한도 유지
    var limitEnabled = true
    var limit = 80                       // 50~100
    /// 한도에서 이만큼 떨어지면 다시 충전 (잦은 충·방전 반복 방지)
    var sailing = 5
    /// 최적화 충전: 고온(배터리 40°C↑)이면 충전 일시정지
    var heatProtection = true
    /// 한도보다 높으면 어댑터 연결 중에도 한도까지 방전
    var dischargeToLimit = false
    /// 한 번만 100%까지 완충 (전원 분리나 완충 시 데몬이 끝냄)
    var topUp = false

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        limitEnabled = try c.decodeIfPresent(Bool.self, forKey: .limitEnabled) ?? true
        limit = min(100, max(50, try c.decodeIfPresent(Int.self, forKey: .limit) ?? 80))
        sailing = min(20, max(1, try c.decodeIfPresent(Int.self, forKey: .sailing) ?? 5))
        heatProtection = try c.decodeIfPresent(Bool.self, forKey: .heatProtection) ?? true
        dischargeToLimit = try c.decodeIfPresent(Bool.self, forKey: .dischargeToLimit) ?? false
        topUp = try c.decodeIfPresent(Bool.self, forKey: .topUp) ?? false
    }
}

struct BatteryControlStatus: Codable {
    var method: String
    var chargingAllowed: Bool
    var discharging: Bool
    var reason: String
    var canDischarge: Bool? = nil
    /// 요청한 1회 완충이 끝났는지. 앱은 이 값을 보고 설정의 완충 요청을 끔.
    var topUpEnded: Bool? = nil
}

struct DaemonStatus: Codable {
    var timestamp: Date
    var mode: FanMode
    var effectiveCurve: String
    var cpuTemp: Double?
    var gpuTemp: Double?
    var load: Double
    var demand: Double?
    var targets: [Double]
    var message: String?
    var battery: BatteryControlStatus?
    var turbo: TurboStatus?
}

enum Paths {
    static let configDir = URL(fileURLWithPath: "/Users/Shared/Corewise")
    static let config = configDir.appendingPathComponent("config.json")
    static let statusDir = URL(fileURLWithPath: "/Library/Application Support/Corewise")
    static let status = statusDir.appendingPathComponent("status.json")
}

/// 데몬 상태 파일 쓰기 조절. 앱에 보이는 값(반올림 기준)이 바뀌었거나, 살아 있음을 알릴 때만 쓴다.
/// 매초 쓰던 것을 줄여 저장 장치 쓰기와 CPU를 아낀다. 앱은 `aliveWindow` 안에 갱신이 있으면 실행 중으로 본다.
struct StatusThrottle {
    /// 내용이 그대로여도 이 간격마다는 쓴다 (앱의 실행 중 판단용)
    static let heartbeat: TimeInterval = 4
    /// 앱이 데몬을 실행 중으로 보는 상태 파일의 최대 나이 (heartbeat + 앱 갱신 주기 2초 + 여유)
    static let aliveWindow: TimeInterval = 10
    private(set) var lastKey: String?
    private(set) var lastWrite = Date.distantPast

    mutating func shouldWrite(_ s: DaemonStatus, now: Date = Date()) -> Bool {
        let k = Self.key(s)
        guard k != lastKey || now.timeIntervalSince(lastWrite) >= Self.heartbeat else { return false }
        lastKey = k
        lastWrite = now
        return true
    }

    /// 시각을 빼고, 화면에서 의미 없는 작은 흔들림은 반올림한 내용
    static func key(_ s: DaemonStatus) -> String {
        var c = s
        c.timestamp = .distantPast
        c.cpuTemp = c.cpuTemp.map { $0.rounded() }
        c.gpuTemp = c.gpuTemp.map { $0.rounded() }
        c.load = (c.load * 20).rounded() / 20
        c.demand = c.demand.map { ($0 * 100).rounded() / 100 }
        c.targets = c.targets.map { ($0 / 25).rounded() * 25 }
        return (try? keyEncoder.encode(c)).map { String(decoding: $0, as: UTF8.self) } ?? UUID().uuidString
    }

    private static let keyEncoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return e }()
}

enum JSON {
    static let enc: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .prettyPrinted; return e }()
    static let dec: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
