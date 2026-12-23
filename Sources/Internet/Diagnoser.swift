enum Diagnoser {
    static func diagnose(_ s: Sample, silentGateways: Set<String>) -> Diagnosis {
        let all = s.interfaces
        if all.isEmpty { return .offline }
        if all.allSatisfy({ $0.address != .valid }) { return .noAddress }

        let failed = all.filter { $0.externalMs == nil }
        guard let firstFailed = failed.first else {
            return s.dnsOK ? .normal : .dns
        }
        if failed.count < all.count {
            return .interfaceOnly(firstFailed.kind)
        }

        // 여기부터는 모든 인터페이스가 외부에 연결되지 않은 상태
        if all.contains(where: { $0.gatewayMs != nil }) { return .beyondRouter }

        // 평소 응답하던 공유기가 조용해졌을 때만 공유기 구간으로 판정
        let usuallyReplies = all.contains {
            $0.address == .valid && silentGateways.contains($0.name) == false
        }
        return usuallyReplies ? .router : .indeterminate
    }
}
