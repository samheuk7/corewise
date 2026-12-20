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
    /// `curveOffset`·`emergencyTemp`는 기본값으로 이 Mac의 값을 쓰며, 테스트에서만 직접 지정합니다.
    static func demand(config: FanConfig, cpu: Double?, gpu: Double?, load: Double,
                       rawCPU: Double? = nil, rawGPU: Double? = nil,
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

        let curve: Curve
        var floor = 0.0
        switch config.mode {
        case .silent: curve = .silent
        case .work:
            curve = .work
            if load > 0.75 { floor = 0.45 } else if load > 0.5 { floor = 0.25 }
        case .performance: curve = .performance
        case .smart:
            if config.boost { curve = .performance }
            else if load > 0.6 { curve = .work; floor = load > 0.85 ? 0.4 : 0.2 }
            else if load > 0.3 { curve = .work }
            else { curve = .silent }
        default: curve = .work
        }
        // GPU는 CPU보다 5°C 여유를 두고 같은 커브 적용
        let g = gpu.map { curve.value($0 - 5 - off) } ?? 0
        let d = max(curve.value(cpu - off), g, floor)
        return (d, curve.name + (floor > 0 ? "+부하" : "") + (config.boost && config.mode == .smart ? "(부스트)" : ""))
    }
}
