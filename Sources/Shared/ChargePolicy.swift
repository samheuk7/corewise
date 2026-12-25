import Foundation

/// 과충전 방지·고온 충전 일시정지 판단. SMC를 건드리지 않는 순수 로직이라 테스트할 수 있습니다.
/// 실제 SMC 쓰기는 데몬(corewised)의 batteryStep이 이 결과대로 합니다.
struct ChargeDecision: Equatable {
    var allow: Bool
    var discharge: Bool
    var heatPaused: Bool
    var reason: String
}

enum ChargePolicy {
    /// - Parameters:
    ///   - chargingAllowed: 지난번에 적용한 충전 허용 상태 (재충전 구간 안에서는 이 값을 유지)
    ///   - heatPaused: 지난번 고온 일시정지 상태 (40°C에서 멈추고 37°C 이하에서 풀림)
    ///   - canDischarge: 이 Mac이 어댑터 연결 중 강제 방전을 지원하는지
    static func decide(percent: Int, pluggedIn: Bool, temperature: Double?, config cfg: BatteryConfig,
                       chargingAllowed: Bool, heatPaused: Bool, canDischarge: Bool) -> ChargeDecision {
        var allow = true, discharge = false, reason = "제한 꺼짐 — 기본 충전"
        var heatPaused = heatPaused
        if cfg.limitEnabled {
            let limit = cfg.topUp ? 100 : cfg.limit
            if percent >= limit { allow = false; reason = "\(limit)% 도달 — 충전 유지(과충전 방지)" }
            else if percent <= limit - cfg.sailing { allow = true; reason = "\(limit)%까지 충전 중" }
            else { allow = chargingAllowed; reason = allow ? "\(limit)%까지 충전 중" : "\(limit - cfg.sailing)~\(limit)% 구간 유지" }
            if cfg.topUp { reason = percent >= 100 ? "완충 완료" : "완충 진행 중 (1회)" }
            if cfg.dischargeToLimit, !cfg.topUp, pluggedIn, canDischarge, percent > limit + 2 {
                discharge = true; reason = "\(limit)%까지 방전 중"
            }
        }
        if cfg.heatProtection, let t = temperature {
            if t >= 40 { heatPaused = true } else if t <= 37 { heatPaused = false }
            if heatPaused && allow { allow = false; reason = String(format: "배터리 %.0f°C — 고온 충전 일시정지", t) }
        }
        return ChargeDecision(allow: allow, discharge: discharge, heatPaused: heatPaused, reason: reason)
    }

    /// SMC 충전 키를 (다시) 써야 하는지.
    /// 잠자기 복귀 등으로 macOS·펌웨어가 키를 되돌리면 막아 둔 충전이 다시 시작되므로, 막혀 있어야 하는데
    /// 실제로 충전 중이면 바로, 그렇지 않아도 주기적으로 다시 씀.
    /// - Parameters:
    ///   - applied: 지난번에 쓴 값
    ///   - charging: 배터리에 실제로 전류가 들어가는 중인지
    ///   - periodic: 주기적 재확인 시점인지 (약 1분마다)
    static func shouldWriteCharging(allow: Bool, applied: Bool, charging: Bool, firstRun: Bool, periodic: Bool) -> Bool {
        if firstRun || allow != applied { return true }
        return !allow && (charging || periodic)
    }

    /// 강제 방전 키를 (다시) 써야 하는지. 방전 중이어야 할 때는 주기적으로 다시 씀.
    /// 데몬이 방전 중에 비정상 종료했다면 키가 켜진 채 남아 있으므로, 처음에는 끄는 값이라도 한 번 씀.
    static func shouldWriteDischarge(discharge: Bool, applied: Bool, firstRun: Bool = false, periodic: Bool) -> Bool {
        firstRun || discharge != applied || (discharge && periodic)
    }
}
