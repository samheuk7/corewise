import Foundation

struct FanInfo: Codable, Identifiable, Equatable {
    var id: Int { index }
    var index: Int
    var name: String
    var actual: Double
    var min: Double
    var max: Double
    var target: Double
    var manual: Bool
    var percent: Double { max > min ? Swift.max(0, Swift.min(1, (actual - min) / (max - min))) : 0 }
}

struct SensorReading: Codable, Identifiable, Equatable {
    var id: String { key }
    var key: String
    var name: String
    var group: SensorGroup
    var value: Double
}

enum SensorGroup: String, Codable, CaseIterable {
    case cpu, gpu, memory, storage, battery, board, ambient
    var title: String {
        switch self {
        case .cpu: return "CPU"; case .gpu: return "GPU"; case .memory: return "메모리"
        case .storage: return "SSD"; case .battery: return "배터리"; case .board: return "보드·기타"
        case .ambient: return "공기·외장"
        }
    }
}

enum Fans {
    static func count() -> Int { Int(SMC.shared.double("FNum") ?? 0) }

    static func name(_ i: Int, of n: Int) -> String {
        n == 2 ? (i == 0 ? "왼쪽 팬" : "오른쪽 팬") : n == 1 ? "팬" : "팬 \(i + 1)"
    }

    static func read(_ i: Int, of n: Int) -> FanInfo? {
        let s = SMC.shared
        guard let ac = s.double("F\(i)Ac") else { return nil }
        let mn = s.double("F\(i)Mn") ?? 0
        var mx = s.double("F\(i)Mx") ?? 0
        if mx <= mn { mx = Swift.max(mn + 1000, 6000) }
        let tg = s.double("F\(i)Tg") ?? ac
        let md = s.double("F\(i)Md") ?? 0
        return FanInfo(index: i, name: name(i, of: n), actual: Swift.max(0, ac), min: mn, max: mx, target: tg, manual: md >= 1)
    }

    static func readAll() -> [FanInfo] {
        let n = count()
        return (0..<n).compactMap { read($0, of: n) }
    }
}

/// SMC 키 전수 조사로 센서를 자동 탐지. Intel(TC*/TG*)과 Apple Silicon(Tp*/Te*/Tg*) 모두 대응.
enum Sensors {
    /// 잘 알려진 키 이름표 (없는 키는 접두사 규칙으로 이름 생성)
    static let names: [String: String] = [
        "TCXC": "CPU 패키지(PECI)", "TC0P": "CPU 근접", "TC0D": "CPU 다이", "TC0E": "CPU 다이 2",
        "TC0F": "CPU 다이 3", "TC0H": "CPU 히트싱크", "TCGC": "CPU 내장 GPU", "TCSA": "CPU 시스템 에이전트",
        "TGDD": "GPU 다이", "TG0D": "GPU 다이", "TG0P": "GPU 근접", "TGVP": "GPU VRAM", "TG0T": "GPU 히트싱크",
        "TB0T": "배터리", "TB1T": "배터리 1", "TB2T": "배터리 2", "TB3T": "배터리 3",
        "TH0x": "SSD", "TH0a": "SSD A", "TH0b": "SSD B", "TH0A": "SSD A", "TH0B": "SSD B",
        "TM0P": "메모리 근접", "TM0S": "메모리 슬롯", "Ts0P": "팜레스트", "Ts1P": "팜레스트 2",
        "Ts0S": "메모리 근접", "TPCD": "PCH 다이", "TW0P": "Wi‑Fi", "TA0P": "주변 공기", "TA1P": "주변 공기 2",
        "TaLC": "흡기 왼쪽", "TaRC": "흡기 오른쪽", "TaLP": "흡기 왼쪽", "TaRF": "흡기 오른쪽",
        "Th1H": "히트파이프 1", "Th2H": "히트파이프 2", "TI0P": "Thunderbolt 1", "TI1P": "Thunderbolt 2",
        "TL0P": "디스플레이", "TN0D": "노스브리지",
        "TCMX": "CPU 최고", "TG1P": "GPU 근접 2", "TGDF": "GPU 다이 2", "TGDG": "GPU 다이 3", "TGDH": "GPU 다이 4",
        "TGVF": "GPU VRAM 2", "Tm0P": "메인보드 메모리", "TH0F": "SSD 컨트롤러", "TH0X": "SSD 최고",
        "TH1a": "SSD 2 A", "TH1b": "SSD 2 B", "TTLD": "Thunderbolt 왼쪽", "TTRD": "Thunderbolt 오른쪽",
        "TA0V": "주변 공기", "Ts1S": "보드 근접", "Ts2S": "보드 근접 2",
    ]

    static func classify(_ k: String) -> (SensorGroup, String)? {
        let c = Array(k)
        guard c.count == 4, c[0] == "T" else { return nil }
        let p2 = String(c[0...1])
        let group: SensorGroup
        switch p2 {
        case "TC": group = k == "TCGC" ? .gpu : .cpu
        case "Tp", "Te": group = .cpu           // Apple Silicon P/E 코어 클러스터
        case "TG", "Tg": group = .gpu
        case "TM", "Tm": group = .memory
        case "TH": group = .storage
        case "TB": group = .battery
        case "TA", "Ta", "Ts", "TL", "TW", "TI": group = .ambient
        default: group = .board
        }
        if let n = names[k] { return (group, n) }
        let label: String
        switch p2 {
        case "Tp": label = "CPU 코어 \(k.suffix(2))"
        case "Te": label = "E 코어 \(k.suffix(2))"
        case "Tg": label = "GPU 클러스터 \(k.suffix(2))"
        case "TC" where c[3] == "C": label = "CPU 코어 \(c[2])"
        default: label = "\(group.title) \(k)"
        }
        return (group, label)
    }

    private static var cache: [(key: String, name: String, group: SensorGroup)]?
    private static var discoveredAt = Date.distantPast
    private static let lock = NSLock()

    /// 센서 목록을 다시 찾을지. 부팅 직후엔 SMC 센서 값이 비정상이라 CPU 센서가 빠질 수 있으므로
    /// CPU 센서가 없으면 30초마다, 있으면 10분마다 다시 찾음.
    static func needsRediscovery(hasCPU: Bool, age: TimeInterval) -> Bool {
        age >= (hasCPU ? 600 : 30)
    }

    static func discover() -> [(key: String, name: String, group: SensorGroup)] {
        lock.lock(); defer { lock.unlock() }
        if let c = cache,
           !needsRediscovery(hasCPU: c.contains(where: { $0.group == .cpu }), age: Date().timeIntervalSince(discoveredAt)) {
            return c
        }
        var out: [(String, String, SensorGroup)] = []
        for k in SMC.shared.allKeys() where k.hasPrefix("T") {
            guard let (g, n) = classify(k), let v = SMC.shared.double(k), v > 10, v < 130 else { continue }
            out.append((k, n, g))
        }
        out.sort { ($0.2.sortKey, $0.0) < ($1.2.sortKey, $1.0) }
        cache = out
        discoveredAt = Date()
        return out
    }

    static func readAll() -> [SensorReading] { read(groups: nil) }

    /// 지정한 그룹의 센서만 읽음 (nil = 전부). 팬 제어와 메뉴바 온도에는 CPU·GPU만 있으면 되므로,
    /// 매초 수십 개의 SMC 키를 읽지 않아도 된다. cpuTemp/gpuTemp 결과는 전부 읽을 때와 같다.
    static func read(groups: Set<SensorGroup>?) -> [SensorReading] {
        discover().compactMap { k in
            if let groups, !groups.contains(k.group) { return nil }
            guard let v = SMC.shared.double(k.key), v > 10, v < 130 else { return nil }
            return SensorReading(key: k.key, name: k.name, group: k.group, value: v)
        }
    }

    /// 제어·긴급 냉각 판단에 쓰는 그룹
    static let controlGroups: Set<SensorGroup> = [.cpu, .gpu]

    /// 제어 기준 CPU 온도: 코어/다이 최댓값 우선, 없으면 근접 센서.
    static func cpuTemp(_ r: [SensorReading]) -> Double? {
        let cpu = r.filter { $0.group == .cpu }
        let die = cpu.filter {
            $0.key.hasPrefix("Tp") || $0.key.hasPrefix("Te") ||
            ($0.key.hasPrefix("TC") && ($0.key.hasSuffix("C") || $0.key.hasSuffix("D") || $0.key.hasSuffix("E") || $0.key.hasSuffix("F")))
        }
        return die.map(\.value).max() ?? cpu.map(\.value).max()
    }

    static func gpuTemp(_ r: [SensorReading]) -> Double? {
        let gpu = r.filter { $0.group == .gpu }
        let die = gpu.filter { $0.key.hasPrefix("Tg") || $0.key.hasSuffix("D") || $0.key == "TCGC" }
        return die.map(\.value).max() ?? gpu.map(\.value).max()
    }
}

extension SensorGroup {
    var sortKey: Int { SensorGroup.allCases.firstIndex(of: self) ?? 99 }
}

/// 전체 CPU 사용률(0~1). 호출 간 델타로 계산.
final class CPULoad {
    private var prev: host_cpu_load_info?

    func sample() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        defer { prev = info }
        guard let p = prev else { return 0 }
        let user = Double(info.cpu_ticks.0 &- p.cpu_ticks.0)
        let sys = Double(info.cpu_ticks.1 &- p.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2 &- p.cpu_ticks.2)
        let nice = Double(info.cpu_ticks.3 &- p.cpu_ticks.3)
        let total = user + sys + idle + nice
        return total > 0 ? (user + sys + nice) / total : 0
    }
}
