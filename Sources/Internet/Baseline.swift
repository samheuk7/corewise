import Foundation

/// 이 Mac의 평소 상태를 기억해, 원래 응답하지 않는 장비를 장애로 오해하지 않게 한다.
struct Baseline {
    private(set) var silentGateways: Set<String> = []
    private var misses: [String: Int] = [:]
    private var dnsHasWorked = false

    init() {}

    /// 판정에 쓸 점검 결과를 돌려준다.
    /// DNS가 한 번도 확인된 적 없다면(권한 거부, 암호화 DNS 등) 실패로 보지 않는다.
    mutating func apply(_ sample: Sample) -> Sample {
        for item in sample.interfaces {
            if item.gatewayMs != nil {
                misses[item.name] = 0
                silentGateways.remove(item.name)
            } else if item.externalMs != nil {
                misses[item.name, default: 0] += 1
                if misses[item.name, default: 0] >= 6 { silentGateways.insert(item.name) }
            }
        }
        var result = sample
        if sample.dnsOK { dnsHasWorked = true }
        if dnsHasWorked == false { result.dnsOK = true }
        return result
    }
}
