import Foundation

enum LinkKind: String, Codable { case wired, wifi }
enum AddressState: String, Codable { case valid, linkLocal, missing }

struct InterfaceSample: Equatable {
    var name: String
    var kind: LinkKind
    var address: AddressState
    var gatewayMs: Double?
    var externalMs: Double?

    init(name: String, kind: LinkKind, address: AddressState,
                gatewayMs: Double?, externalMs: Double?) {
        self.name = name
        self.kind = kind
        self.address = address
        self.gatewayMs = gatewayMs
        self.externalMs = externalMs
    }
}

struct Sample: Equatable {
    var date: Date
    var interfaces: [InterfaceSample]
    var dnsOK: Bool

    init(date: Date, interfaces: [InterfaceSample], dnsOK: Bool) {
        self.date = date
        self.interfaces = interfaces
        self.dnsOK = dnsOK
    }
}

enum Diagnosis: Equatable, Codable {
    case normal, offline, noAddress, interfaceOnly(LinkKind)
    case router, beyondRouter, dns, indeterminate
}
