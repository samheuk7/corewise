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

/// 온도 평활: 상승엔 빠르게(60%), 하강엔 천천히(15%) 따라감.
enum TempSmoothing {
    static func ema(_ old: Double?, _ new: Double?) -> Double? {
        guard let new else { return nil }
        guard let old else { return new }
        return old + (new - old) * (new > old ? 0.6 : 0.15)
    }
}
