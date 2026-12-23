import XCTest
@testable import CorewiseInternet

/// 외부 인터넷 없이 확인할 수 있는 것만 자동으로 검사한다.
final class ProbeTests: XCTestCase {
    func testPingLoopback() async {
        let time = await Ping.once(host: "127.0.0.1", interface: "lo0", timeout: 2)
        XCTAssertNotNil(time)
    }

    func testTCPRefusedReturnsNil() async {
        let time = await TCPProbe.connect(host: "127.0.0.1", port: 1, interface: "lo0", timeout: 2)
        XCTAssertNil(time)
    }

    func testDNSQueryBytes() {
        let bytes = DNSProbe.queryBytes(name: "apple.com", id: 0x1234)
        let question: [UInt8] = [5] + Array("apple".utf8) + [3] + Array("com".utf8) + [0, 0, 1, 0, 1]
        XCTAssertEqual(Array(bytes.prefix(2)), [0x12, 0x34])
        XCTAssertEqual(Array(bytes.suffix(question.count)), question)
    }

    func testDNSNoServers() async {
        let answered = await DNSProbe.query(name: "apple.com", servers: [], timeout: 1)
        XCTAssertFalse(answered)
    }

    func testUnusedInterfaceIsIgnored() {
        let wired = ActiveInterface(name: "en5", kind: .wired, address: .valid, gateway: "192.0.2.1")
        let idle = ActiveInterface(name: "en9", kind: .wired, address: .missing, gateway: nil)
        XCTAssertEqual(Sampler.relevant([wired, idle], hadAddress: ["en5"]), [wired])
        XCTAssertEqual(Sampler.relevant([wired, idle], hadAddress: ["en5", "en9"]), [wired, idle])
        XCTAssertEqual(Sampler.relevant([idle], hadAddress: []), [idle])
    }
}
