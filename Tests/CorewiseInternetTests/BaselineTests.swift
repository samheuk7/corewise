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

    private func pair(wired: Double?, wifi: Double?) -> Sample {
        Sample(date: Date(), interfaces: [
            InterfaceSample(name: "en5", kind: .wired, address: .valid, gatewayMs: 1, externalMs: wired),
            InterfaceSample(name: "en0", kind: .wifi, address: .valid, gatewayMs: 1, externalMs: wifi),
        ], dnsOK: true)
    }

    func testConnectionThatNeverHadInternetIsIgnored() {
        var baseline = Baseline()
        // 유선은 NAS 전용
        XCTAssertEqual(baseline.apply(pair(wired: nil, wifi: 20)).interfaces.map(\.name), ["en0"])
        // 와이파이가 끊기면 그대로 장애로 본다
        XCTAssertEqual(baseline.apply(pair(wired: nil, wifi: nil)).interfaces.map(\.name), ["en0"])
    }

    func testConnectionThatHadInternetIsKept() {
        var baseline = Baseline()
        _ = baseline.apply(pair(wired: 10, wifi: 20))
        XCTAssertEqual(baseline.apply(pair(wired: nil, wifi: 20)).interfaces.count, 2)
    }

    func testNothingIsDroppedBeforeAnyConnectionWorked() {
        var baseline = Baseline()
        XCTAssertEqual(baseline.apply(pair(wired: nil, wifi: nil)).interfaces.count, 2)
    }

    func testOnlyOfflineConnectionLeftIsNotDropped() {
        var baseline = Baseline()
        _ = baseline.apply(pair(wired: nil, wifi: 20))
        XCTAssertEqual(baseline.apply(sample(gw: 1, ext: nil)).interfaces.map(\.name), ["en5"])
    }

    func testWifiOnlyIsNotInternetOutage() {
        XCTAssertEqual(Diagnosis.interfaceOnly(.wifi).alertTitle, "와이파이만 끊김")
        XCTAssertFalse(Diagnosis.interfaceOnly(.wifi).affectsInternet)
        XCTAssertEqual(Diagnosis.beyondRouter.alertTitle, "인터넷 끊김")
        XCTAssertTrue(Diagnosis.beyondRouter.affectsInternet)
    }
}
