import Darwin
import Foundation

/// 연결이 맺어지는지만 확인하고 바로 끊는다. 데이터는 보내지 않는다.
enum TCPProbe {
    static func connect(host: String, port: UInt16, interface: String,
                               timeout: TimeInterval) async -> Double? {
        await SocketSupport.run {
            open(host: host, port: port, interface: interface, timeout: timeout)
        }
    }

    private static func open(host: String, port: UInt16, interface: String,
                             timeout: TimeInterval) -> Double? {
        guard let address = SocketSupport.ipv4(host, port: port) else { return nil }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard SocketSupport.bind(fd, to: interface),
              fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { return nil }

        let start = DispatchTime.now().uptimeNanoseconds
        let result = withUnsafePointer(to: address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { target in
                Darwin.connect(fd, target, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result == 0 { return SocketSupport.milliseconds(since: start) }
        guard errno == EINPROGRESS,
              SocketSupport.wait(fd, for: POLLOUT, until: SocketSupport.deadline(after: timeout))
        else { return nil }

        var failure: Int32 = 0
        var size = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &failure, &size) == 0, failure == 0 else { return nil }
        return SocketSupport.milliseconds(since: start)
    }
}
