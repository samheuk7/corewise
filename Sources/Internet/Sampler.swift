import Foundation

/// 한 번의 점검을 모아 Sample로 만든다.
actor Sampler {
    /// 연결만 확인하는 외부 주소: Cloudflare, Google, Quad9
    static let targets = ["1.1.1.1", "8.8.8.8", "9.9.9.9"]

    private var hadAddress: Set<String> = []

    init() {}

    func sample() async -> Sample {
        let date = Date()
        let found = InterfaceFinder.active()
        hadAddress.formUnion(found.filter { $0.address == .valid }.map(\.name))
        let interfaces = Self.relevant(found, hadAddress: hadAddress)
        let servers = InterfaceFinder.dnsServers()

        async let dnsOK = DNSProbe.query(name: "apple.com", servers: servers, timeout: 3)
        async let external = Self.externalTimes(interfaces)
        let gateways = await Self.gatewayTimes(interfaces)
        let externalTimes = await external

        let samples = interfaces.map {
            InterfaceSample(name: $0.name, kind: $0.kind, address: $0.address,
                            gatewayMs: gateways[$0.name], externalMs: externalTimes[$0.name])
        }
        return Sample(date: date, interfaces: samples, dnsOK: await dnsOK)
    }

    /// 다른 연결이 정상일 때, IP를 받은 적 없는 인터페이스는 쓰지 않는 장치로 보고 무시한다.
    static func relevant(_ list: [ActiveInterface], hadAddress: Set<String>) -> [ActiveInterface] {
        guard list.contains(where: { $0.address == .valid }) else { return list }
        return list.filter { $0.address == .valid || hadAddress.contains($0.name) }
    }

    /// 공유기가 ping 응답을 제한할 수 있어 2초 간격으로 차례로 보낸다.
    private static func gatewayTimes(_ interfaces: [ActiveInterface]) async -> [String: Double] {
        var result: [String: Double] = [:]
        var isFirst = true
        for interface in interfaces {
            guard let gateway = interface.gateway else { continue }
            if isFirst == false { try? await Task.sleep(nanoseconds: 2_000_000_000) }
            isFirst = false
            result[interface.name] = await Ping.once(host: gateway, interface: interface.name, timeout: 2)
        }
        return result
    }

    private static func externalTimes(_ interfaces: [ActiveInterface]) async -> [String: Double] {
        await withTaskGroup(of: (String, Double?).self) { group in
            for interface in interfaces where interface.address == .valid {
                let name = interface.name
                for host in targets {
                    group.addTask {
                        (name, await TCPProbe.connect(host: host, port: 443, interface: name, timeout: 3))
                    }
                }
            }
            var best: [String: Double] = [:]
            for await (name, time) in group {
                guard let time else { continue }
                best[name] = min(best[name] ?? time, time)
            }
            return best
        }
    }
}
