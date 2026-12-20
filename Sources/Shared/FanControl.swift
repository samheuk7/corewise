import Foundation

/// 팬 목표 RPM을 한 번(1초)에 얼마나 움직일지. 소음이 출렁이지 않도록 오를 땐 빠르게, 내릴 땐 천천히.
enum FanRamp {
    static let upPerStep = 0.25     // 범위의 25%/초
    static let downPerStep = 0.04   // 범위의 4%/초

    /// 현재 목표값에서 출력 요구량(0~1)을 향해 한 단계 움직인 다음 목표값. 항상 min~max 안.
    static func next(current: Double, demand: Double, min lo: Double, max hi: Double) -> Double {
        let want = lo + demand * (hi - lo)
        let up = (hi - lo) * upPerStep
        let down = (hi - lo) * downPerStep
        var next = want > current ? Swift.min(want, current + up) : Swift.max(want, current - down)
        next = Swift.min(hi, Swift.max(lo, next))
        return next
    }
}

/// 센서 값이 잠깐 안 읽혀도(SMC 일시 오류) 곧바로 시스템 제어로 넘기지 않도록 마지막 값을 몇 초 유지.
/// 그래야 팬 제어가 한 번의 읽기 실패로 껐다 켜지며 소음이 출렁이지 않음.
struct SensorHold {
    static let maxMisses = 5   // 1초마다 읽으므로 약 5초
    private(set) var value: Double?
    private(set) var misses = 0

    /// 새 읽기를 반영한 평활 온도. 읽기가 maxMisses번 넘게 연속으로 실패하면 nil.
    mutating func update(_ reading: Double?) -> Double? {
        if let reading {
            misses = 0
            value = TempSmoothing.ema(value, reading)
        } else if value != nil {
            misses += 1
            if misses > SensorHold.maxMisses { value = nil; misses = 0 }
        }
        return value
    }
}

/// 온도 평활: 상승엔 빠르게(60%), 하강엔 천천히(15%) 따라감.
enum TempSmoothing {
    static func ema(_ old: Double?, _ new: Double?) -> Double? {
        guard let new else { return nil }
        guard let old else { return new }
        return old + (new - old) * (new > old ? 0.6 : 0.15)
    }
}
