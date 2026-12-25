import Foundation

/// 이 Mac의 평소 상태를 기억해, 원래 응답하지 않는 장비를 장애로 오해하지 않게 한다.
struct Baseline {
    private(set) var silentGateways: Set<String> = []
    private var misses: [String: Int] = [:]
    private var dnsHasWorked = false
    /// 외부에 한 번이라도 연결된 적이 있는 인터페이스
    private var reached: Set<String> = []

    init() {}

    /// 판정에 쓸 점검 결과를 돌려준다.
    /// DNS가 한 번도 확인된 적 없다면(권한 거부, 암호화 DNS 등) 실패로 보지 않는다.
    mutating func apply(_ sample: Sample) -> Sample {
        for item in sample.interfaces {
            if item.externalMs != nil { reached.insert(item.name) }
            if item.gatewayMs != nil {
                misses[item.name] = 0
                silentGateways.remove(item.name)
            } else if item.externalMs != nil {
                misses[item.name, default: 0] += 1
                if misses[item.name, default: 0] >= 6 { silentGateways.insert(item.name) }
            }
        }
        var result = sample
        // NAS 전용 유선처럼 원래 인터넷이 안 되는 연결은 장애로 보지 않는다. 그 연결만 남았으면 그대로 둔다.
        let online = sample.interfaces.filter { reached.contains($0.name) }
        if online.isEmpty == false { result.interfaces = online }
        if sample.dnsOK { dnsHasWorked = true }
        if dnsHasWorked == false { result.dnsOK = true }
        return result
    }
}
