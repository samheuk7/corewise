import Darwin
import Foundation
import SystemConfiguration

struct ActiveInterface: Equatable {
    var name: String
    var kind: LinkKind
    var address: AddressState
    var gateway: String?

    init(name: String, kind: LinkKind, address: AddressState, gateway: String?) {
        self.name = name
        self.kind = kind
        self.address = address
        self.gateway = gateway
    }
}

enum InterfaceFinder {
    /// 케이블이나 와이파이가 연결된 물리 인터페이스
    static func active() -> [ActiveInterface] {
        guard let store = makeStore() else { return [] }
        let addresses = ipv4States()
        let routers = gateways(in: store)
        return hardwareKinds()
            .filter { isLinked($0.key, in: store) }
            .map { name, kind in
                ActiveInterface(name: name, kind: kind,
                                address: addresses[name] ?? .missing, gateway: routers[name])
            }
            .sorted { $0.name < $1.name }
    }

    static func dnsServers() -> [String] {
        guard let store = makeStore(),
              let dns = dictionary("State:/Network/Global/DNS", in: store) else { return [] }
        return dns["ServerAddresses"] as? [String] ?? []
    }

    private static func makeStore() -> SCDynamicStore? {
        SCDynamicStoreCreate(nil, "Corewise" as CFString, nil, nil)
    }

    private static func dictionary(_ key: String, in store: SCDynamicStore) -> [String: Any]? {
        SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any]
    }

    private static func isLinked(_ name: String, in store: SCDynamicStore) -> Bool {
        dictionary("State:/Network/Interface/\(name)/Link", in: store)?["Active"] as? Bool ?? false
    }

    private static func gateways(in store: SCDynamicStore) -> [String: String] {
        let pattern = "State:/Network/Service/[^/]+/IPv4" as CFString
        let keys = SCDynamicStoreCopyKeyList(store, pattern) as? [String] ?? []
        var result: [String: String] = [:]
        for key in keys {
            guard let service = dictionary(key, in: store),
                  let name = service["InterfaceName"] as? String,
                  let router = service["Router"] as? String else { continue }
            result[name] = router
        }
        return result
    }

    private static func hardwareKinds() -> [String: LinkKind] {
        let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        var result: [String: LinkKind] = [:]
        for interface in all {
            guard let name = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let type = SCNetworkInterfaceGetInterfaceType(interface) as String? else { continue }
            let title = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String? ?? ""
            if title.contains("iBridge") { continue }   // T2 칩 내부 통신용
            if type == kSCNetworkInterfaceTypeIEEE80211 as String {
                result[name] = .wifi
            } else if type == kSCNetworkInterfaceTypeEthernet as String {
                result[name] = .wired
            }
        }
        return result
    }

    private static func ipv4States() -> [String: AddressState] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [:] }
        defer { freeifaddrs(head) }

        var result: [String: AddressState] = [:]
        var node = head
        while let current = node {
            node = current.pointee.ifa_next
            guard let address = current.pointee.ifa_addr,
                  address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let name = String(cString: current.pointee.ifa_name)
            let raw = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            let isLinkLocal = raw >> 16 == 0xA9FE   // 169.254.x.x
            if isLinkLocal == false {
                result[name] = .valid
            } else if result[name] == nil {
                result[name] = .linkLocal
            }
        }
        return result
    }
}
