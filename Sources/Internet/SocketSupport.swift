import Darwin
import Foundation

enum SocketSupport {
    static func ipv4(_ host: String, port: UInt16) -> sockaddr_in? {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return nil }
        return address
    }

    /// 지정한 인터페이스로만 통신하게 한다. VPN이나 다른 연결로 새지 않는다.
    static func bind(_ fd: Int32, to interface: String) -> Bool {
        var index = if_nametoindex(interface)
        guard index > 0 else { return false }
        let size = socklen_t(MemoryLayout<UInt32>.size)
        return setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, size) == 0
    }

    /// 남은 시간 안에 소켓이 준비되면 true
    static func wait(_ fd: Int32, for event: Int32, until deadline: UInt64) -> Bool {
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else { return false }
            let remaining = Int32((deadline - now) / 1_000_000) + 1
            var item = pollfd(fd: fd, events: Int16(event), revents: 0)
            let result = poll(&item, 1, remaining)
            if result > 0 { return true }
            if result < 0 && errno == EINTR { continue }
            return false
        }
    }

    static func deadline(after timeout: TimeInterval) -> UInt64 {
        DispatchTime.now().uptimeNanoseconds + UInt64(timeout * 1_000_000_000)
    }

    static func milliseconds(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    /// 기다리는 작업을 별도 스레드에서 실행한다.
    static func run<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: work())
            }
        }
    }
}
