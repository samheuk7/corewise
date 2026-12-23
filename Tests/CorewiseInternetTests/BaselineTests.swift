import XCTest
@testable import CorewiseInternet

final class BaselineTests: XCTestCase {
    private func sample(gw: Double?, ext: Double?, dns: Bool = true) -> Sample {
        let item = InterfaceSample(name: "en5", kind: .wired, address: .valid,
                                   gatewayMs: gw, externalMs: ext)
        return Sample(date: Date(), interfaces: [item], dnsOK: dns)
    }

    func testGatewayBecomesSilentAfterSixMisses() {
        var baseline = Baseline()
        for _ in 1...5 { _ = baseline.apply(sample(gw: nil, ext: 30)) }
        XCTAssertTrue(baseline.silentGateways.isEmpty)
        _ = baseline.apply(sample(gw: nil, ext: 30))
        XCTAssertEqual(baseline.silentGateways, ["en5"])
    }

    func testGatewayReplyClearsSilence() {
        var baseline = Baseline()
        for _ in 1...6 { _ = baseline.apply(sample(gw: nil, ext: 30)) }
        _ = baseline.apply(sample(gw: 1, ext: 30))
        XCTAssertTrue(baseline.silentGateways.isEmpty)
    }

    func testOutageDoesNotCountAsSilence() {
        var baseline = Baseline()
        for _ in 1...10 { _ = baseline.apply(sample(gw: nil, ext: nil)) }
        XCTAssertTrue(baseline.silentGateways.isEmpty)
    }

    func testDNSNeverWorkedIsIgnored() {
        var baseline = Baseline()
        XCTAssertTrue(baseline.apply(sample(gw: 1, ext: 30, dns: false)).dnsOK)
    }

    func testDNSFailureAfterSuccess() {
        var baseline = Baseline()
        _ = baseline.apply(sample(gw: 1, ext: 30, dns: true))
        XCTAssertFalse(baseline.apply(sample(gw: 1, ext: 30, dns: false)).dnsOK)
    }

    func testWifiOnlyIsNotInternetOutage() {
        XCTAssertEqual(Diagnosis.interfaceOnly(.wifi).alertTitle, "와이파이만 끊김")
        XCTAssertFalse(Diagnosis.interfaceOnly(.wifi).affectsInternet)
        XCTAssertEqual(Diagnosis.beyondRouter.alertTitle, "인터넷 끊김")
        XCTAssertTrue(Diagnosis.beyondRouter.affectsInternet)
    }
}
