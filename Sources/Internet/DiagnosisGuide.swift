extension Diagnosis {
    /// 이 Mac에서 인터넷을 쓸 수 없는 상태인지. 이번 달 장애 합계에 쓴다.
    var affectsInternet: Bool {
        switch self {
        case .noAddress, .router, .beyondRouter, .dns, .indeterminate: return true
        case .normal, .offline, .interfaceOnly: return false
        }
    }

    var alertTitle: String {
        switch self {
        case .normal: return "인터넷 정상"
        case .offline: return "네트워크에 연결되지 않음"
        case .interfaceOnly(.wifi): return "와이파이만 끊김"
        case .interfaceOnly(.wired): return "유선만 끊김"
        case .dns: return "DNS 응답 없음"
        case .noAddress, .router, .beyondRouter, .indeterminate: return "인터넷 끊김"
        }
    }

    var recoveryTitle: String {
        switch self {
        case .interfaceOnly(.wifi): return "와이파이 복구"
        case .interfaceOnly(.wired): return "유선 복구"
        default: return "인터넷 복구"
        }
    }

    var advice: String {
        switch self {
        case .normal:
            return "모든 연결이 정상입니다."
        case .offline:
            return "와이파이가 켜져 있는지, 랜선이 꽂혀 있는지 확인하세요."
        case .noAddress:
            return "공유기에서 IP를 받지 못했습니다. 공유기 전원을 껐다 30초 뒤 켜 보세요."
        case .interfaceOnly(.wifi):
            return "유선은 정상입니다. 와이파이를 껐다 켜고 공유기와의 거리를 확인하세요."
        case .interfaceOnly(.wired):
            return "와이파이는 정상입니다. 랜선 양쪽을 다시 꽂아 보세요."
        case .router:
            return "공유기가 응답하지 않습니다. 공유기 전원과 랜선을 확인하세요."
        case .beyondRouter:
            return "공유기까지는 정상입니다. 모뎀 전원과 공유기-모뎀 사이 랜선을 확인하고, 그대로면 통신사에 알리세요."
        case .dns:
            return "DNS 서버가 응답하지 않아 웹사이트가 열리지 않을 수 있습니다."
        case .indeterminate:
            return "외부에 연결되지 않습니다. 공유기와 모뎀을 차례로 확인하세요."
        }
    }
}
