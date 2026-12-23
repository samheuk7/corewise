import XCTest
@testable import CorewiseInternet

final class DiagnoserTests: XCTestCase {
    func iface(_ kind: LinkKind, addr: AddressState = .valid,
               gw: Double? = 1, ext: Double? = 30) -> InterfaceSample {
        InterfaceSample(name: kind == .wired ? "en5" : "en0", kind: kind,
                        address: addr, gatewayMs: gw, externalMs: ext)
    }

    func diagnose(_ list: [InterfaceSample], dns: Bool = true,
                  silent: Set<String> = []) -> Diagnosis {
        Diagnoser.diagnose(Sample(date: Date(), interfaces: list, dnsOK: dns),
                           silentGateways: silent)
    }

    func testNormal() {
        XCTAssertEqual(diagnose([iface(.wired)]), .normal)
    }

    func testOffline() {
        XCTAssertEqual(diagnose([], dns: false), .offline)
    }

    func testNoAddressOnlyWhenAllFail() {
        let list = [iface(.wired, addr: .linkLocal, gw: nil, ext: nil),
                    iface(.wifi, addr: .missing, gw: nil, ext: nil)]
        XCTAssertEqual(diagnose(list, dns: false), .noAddress)
    }

    func testWifiLinkLocalWhileWiredWorks() {
        let list = [iface(.wired),
                    iface(.wifi, addr: .linkLocal, gw: nil, ext: nil)]
        XCTAssertEqual(diagnose(list), .interfaceOnly(.wifi))
    }

    func testWifiOffWhileWiredWorks() {
        XCTAssertEqual(diagnose([iface(.wired)]), .normal)
    }

    func testRouter() {
        XCTAssertEqual(diagnose([iface(.wired, gw: nil, ext: nil)], dns: false), .router)
    }

    func testBeyondRouter() {
        XCTAssertEqual(diagnose([iface(.wired, ext: nil)], dns: false), .beyondRouter)
    }

    func testAnyGatewayReplyMeansBeyondRouter() {
        let list = [iface(.wired, ext: nil), iface(.wifi, gw: nil, ext: nil)]
        XCTAssertEqual(diagnose(list, dns: false), .beyondRouter)
    }

    func testDNS() {
        XCTAssertEqual(diagnose([iface(.wired)], dns: false), .dns)
    }

    func testSilentGatewayIsIndeterminate() {
        let list = [iface(.wired, gw: nil, ext: nil)]
        XCTAssertEqual(diagnose(list, dns: false, silent: ["en5"]), .indeterminate)
    }

    func testSilentGatewayButOnline() {
        XCTAssertEqual(diagnose([iface(.wired, gw: nil)], silent: ["en5"]), .normal)
    }
}
