import Foundation

/// 온도→팬 출력(0~1) 커브. Intel 기준값이며 Apple Silicon은 Machine.curveOffset만큼 높여 적용.
struct Curve {
    let name: String
    let points: [(t: Double, p: Double)]

    func value(_ t: Double) -> Double {
        guard let f = points.first, let l = points.last else { return 0 }
        if t <= f.t { return f.p }
        if t >= l.t { return l.p }
        for (a, b) in zip(points, points.dropFirst()) where t <= b.t {
            return a.p + (b.p - a.p) * (t - a.t) / (b.t - a.t)
        }
        return l.p
    }

    static let silent = Curve(name: "조용히", points: [(60, 0), (78, 0), (86, 0.35), (92, 0.7), (97, 1)])
    static let work = Curve(name: "작업", points: [(50, 0), (62, 0.15), (72, 0.4), (82, 0.7), (90, 1)])
    static let performance = Curve(name: "고성능", points: [(40, 0.25), (55, 0.45), (68, 0.75), (78, 1)])
}

extension CustomCurve {
    var curve: Curve { Curve(name: "내 커브", points: zip(Self.temps, Self.sanitized(percents)).map { (t: $0, p: $1) }) }
}

/// CPU 부하를 단계로 나눔. 부하가 기준 근처에서 오르내릴 때 팬 커브가 계속 바뀌어 소음이 출렁이지 않도록,
/// 올라갈 때와 내려올 때의 기준을 다르게 두고, 내려올 때는 부하가 잠시 계속 낮아야 바꾼다.
struct LoadGate {
    /// 단계마다 (올라가는 기준, 내려오는 기준)
    let steps: [(enter: Double, leave: Double)]
    /// 내려오는 기준보다 낮은 상태가 이만큼(초) 이어져야 한 단계 내려감
    static let holdSeconds = 15
    private(set) var level = 0
    private var below = 0

    init(_ steps: [(enter: Double, leave: Double)]) { self.steps = steps }

    /// 1초마다 부름
    mutating func update(_ load: Double) -> Int {
        let up = instant(load)
        if up > level {
            level = up; below = 0
        } else if level > 0, load < steps[level - 1].leave {
            below += 1
            if below >= Self.holdSeconds { level -= 1; below = 0 }
        } else {
            below = 0
        }
        return level
    }

    /// 지난 상태를 보지 않은 단계
    func instant(_ load: Double) -> Int { steps.filter { load > $0.enter }.count }
}

/// 팬 커브 선택에 쓰는 부하 단계
struct FanLoad: Equatable {
    var smart: Int     // 0 한가함, 1 작업, 2 바쁨, 3 매우 바쁨
    var work: Int      // 0 보통, 1 바쁨, 2 매우 바쁨
    var boost: Bool    // 부스트 앱이 실제로 일하는 중으로 볼 만한 부하인지

    static func instant(_ load: Double) -> FanLoad {
        let g = FanLoadGates()
        return FanLoad(smart: g.smart.instant(load), work: g.work.instant(load), boost: g.boost.instant(load) > 0)
    }
}

struct FanLoadGates {
    var smart = LoadGate([(0.30, 0.20), (0.60, 0.50), (0.85, 0.75)])
    var work = LoadGate([(0.50, 0.40), (0.75, 0.65)])
    var boost = LoadGate([(0.15, 0.10)])

    mutating func update(_ load: Double) -> FanLoad {
        FanLoad(smart: smart.update(load), work: work.update(load), boost: boost.update(load) > 0)
    }
}

enum Policy {
    static var emergencyTemp: Double { Machine.emergencyTemp }

    /// 긴급 냉각 여부. 평활 온도(EMA)와 이번 측정의 원시 온도 중 하나라도 기준에 닿으면 true.
    /// EMA는 급상승 시 한 박자 늦을 수 있어 원시값도 함께 본다.
    static func isEmergency(cpu: Double?, gpu: Double?, rawCPU: Double? = nil, rawGPU: Double? = nil,
                            threshold: Double) -> Bool {
        [cpu, gpu, rawCPU, rawGPU].contains { ($0 ?? 0) >= threshold }
    }

    /// nil = 시스템 자동에 맡김
    /// `rawCPU`·`rawGPU`: 이번 측정의 원시 온도 (긴급 판단에만 사용)
    /// `level`: 부하 단계 (데몬은 지난 상태를 기억하는 FanLoadGates의 값을 넘김)
    /// `curveOffset`·`emergencyTemp`는 기본값으로 이 Mac의 값을 쓰며, 테스트에서만 직접 지정합니다.
    static func demand(config: FanConfig, cpu: Double?, gpu: Double?, load: Double,
                       level: FanLoad? = nil, rawCPU: Double? = nil, rawGPU: Double? = nil,
                       curveOffset off: Double = Machine.curveOffset,
                       emergencyTemp emergency: Double = Machine.emergencyTemp) -> (Double?, String) {
        if config.mode == .system { return (nil, "시스템") }
        // 긴급 냉각은 고정·최대 모드보다 먼저 확인 (고정 0%에서도 과열 시 최대 출력)
        if isEmergency(cpu: cpu, gpu: gpu, rawCPU: rawCPU, rawGPU: rawGPU, threshold: emergency) {
            return (1, "긴급 냉각")
        }
        if config.mode == .max { return (1, "최대") }
        // 고정 모드도 온도를 못 읽으면 과열을 감지할 수 없으므로 시스템 제어에 맡김
        guard let cpu else { return (nil, "센서 없음 → 시스템") }
        if config.mode == .fixed { return (min(1, max(0, config.fixedPercent)), "고정") }

        let level = level ?? .instant(load)
        // 부스트 앱이 켜져 있기만 하고 하는 일이 없으면 평소처럼 조용히 둠
        let boosted = config.mode == .smart && config.boost && level.boost
        let curve: Curve
        var floor = 0.0
        switch config.mode {
        case .silent: curve = .silent
        case .work:
            curve = .work
            floor = [0, 0.25, 0.45][level.work]
        case .performance: curve = .performance
        case .custom: curve = config.custom.curve
        case .smart:
            if boosted { curve = .performance }
            else { curve = level.smart == 0 ? .silent : .work; floor = [0, 0, 0.2, 0.4][level.smart] }
        default: curve = .work
        }
        let off = config.mode == .custom ? 0 : off   // 직접 정한 온도는 칩에 맞춰 옮기지 않음
        // GPU는 CPU보다 5°C 여유를 두고 같은 커브 적용
        let g = gpu.map { curve.value($0 - 5 - off) } ?? 0
        let d = max(curve.value(cpu - off), g, floor)
        let name = floor > 0 ? "\(curve.name)+부하" : curve.name
        return (d, boosted ? "\(name)(부스트)" : name)
    }
}
