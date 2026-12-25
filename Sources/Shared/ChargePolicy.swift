import Foundation

/// 과충전 방지·고온 충전 일시정지 판단. SMC를 건드리지 않는 순수 로직이라 테스트할 수 있습니다.
/// 실제 SMC 쓰기는 데몬(corewised)의 batteryStep이 이 결과대로 합니다.
struct ChargeDecision: Equatable {
    var allow: Bool
    var discharge: Bool
    var heatPaused: Bool
    var reason: String
}

/// 충전 한도를 하드웨어에 저장하는 Mac(Intel, BCLM)의 판단 결과.
struct HardwareLimitDecision: Equatable {
    /// 하드웨어에 넣어 둘 충전 한도 (50~100%)
    var limit: Int
    /// 데몬이 끝난 뒤에도 남겨 둘 한도. 고온 일시정지처럼 잠깐만 낮춘 값은 남기지 않음.
    var baseLimit: Int
    /// 지금 충전해도 되는 상태인지 (화면 표시용)
    var allow: Bool
    var discharge: Bool
    var heatPaused: Bool
    var reason: String
}

enum ChargePolicy {
    static let heatPauseAt = 40.0
    static let heatResumeAt = 37.0
    /// 하드웨어 한도로 넣을 수 있는 가장 낮은 값. 배터리가 이보다 낮으면 한도로는 충전을 멈출 수 없음.
    static let lowestHardwareLimit = 50

    static func heatPaused(was: Bool, temperature t: Double) -> Bool {
        t >= heatPauseAt ? true : t <= heatResumeAt ? false : was
    }

    /// 완충으로 볼지. 표시가 100%까지 오르지 않는 배터리도 있어, 95% 이상이면 macOS의 완충 판단도 받아들임.
    /// (한도를 80%로 둔 상태에서도 macOS는 완충이라고 알릴 수 있어 비율을 함께 봄)
    static func isFull(percent: Int, fullyCharged: Bool) -> Bool {
        percent >= 100 || (percent >= 95 && fullyCharged)
    }

    /// 한도를 하드웨어가 지키는 Mac(Intel, BCLM). 잠자기나 종료 중에는 데몬이 충전을 멈출 수 없으므로,
    /// 한도에 닿기 전이라도 한도 값을 늘 넣어 둔다. 재충전을 시작하는 지점은 하드웨어가 정한다.
    static func decideHardwareLimit(percent: Int, pluggedIn: Bool, charging: Bool, temperature: Double?,
                                    config cfg: BatteryConfig, heatPaused: Bool, canDischarge: Bool) -> HardwareLimitDecision {
        let base = cfg.limitEnabled && !cfg.topUp ? cfg.limit : 100
        var d = HardwareLimitDecision(limit: base, baseLimit: base, allow: true, discharge: false, heatPaused: false, reason: "")
        if !cfg.limitEnabled {
            d.reason = "제한 꺼짐 — 기본 충전"
        } else if cfg.topUp {
            d.reason = "완충 진행 중 (1회)"
        } else if cfg.dischargeToLimit, pluggedIn, canDischarge, percent > base + 2 {
            d.allow = false; d.discharge = true
            d.reason = "\(base)%까지 방전 중"
        } else if percent >= base {
            d.allow = false
            d.reason = "\(base)% 도달 — 충전 유지(과충전 방지)"
        } else {
            d.allow = charging || !pluggedIn
            d.reason = charging ? "\(base)%까지 충전 중" : "\(base)% 한도 유지"
        }
        guard cfg.heatProtection else { return d }
        d.heatPaused = temperature.map { Self.heatPaused(was: heatPaused, temperature: $0) } ?? heatPaused
        if d.heatPaused, let t = temperature {
            d.limit = min(base, lowestHardwareLimit)
            if percent < lowestHardwareLimit {
                d.reason = String(format: "배터리 %.0f°C — %d%% 아래에서는 충전을 멈출 수 없음", t, lowestHardwareLimit)
            } else if percent < base {
                d.allow = false
                d.reason = String(format: "배터리 %.0f°C — 고온 충전 일시정지", t)
            }
        }
        return d
    }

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
            heatPaused = Self.heatPaused(was: heatPaused, temperature: t)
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

/// "한 번만 100% 완충"이 지금 유효한지. 앱이 꺼져 있어도 데몬이 스스로 끝낼 수 있게 상태를 기억한다.
/// 전원을 빼거나 완충되면 끝나고, 설정이 꺼졌다가 다시 켜져야 새로 시작한다.
struct TopUpLatch {
    /// 데몬이 시작할 때 이미 켜져 있던 완충은 지난번에 남은 것이므로 끝난 것으로 봄
    private(set) var ended = true

    /// 설정을 읽을 때마다 부름. 완충 요청이 꺼지면 다음 요청을 새로 받을 준비를 함.
    mutating func configLoaded(requested: Bool) {
        if !requested { ended = false }
    }

    mutating func isActive(requested: Bool, percent: Int, pluggedIn: Bool, fullyCharged: Bool) -> Bool {
        guard requested, !ended else { return false }
        if !pluggedIn || ChargePolicy.isFull(percent: percent, fullyCharged: fullyCharged) { ended = true }
        return !ended
    }
}
