import Darwin
import Foundation

/// 관리자 권한이 필요 없는 ICMP 소켓으로 한 번만 확인한다.
enum Ping {
    static func once(host: String, interface: String, timeout: TimeInterval) async -> Double? {
        await SocketSupport.run { send(host: host, interface: interface, timeout: timeout) }
    }

    private static func send(host: String, interface: String, timeout: TimeInterval) -> Double? {
        guard let address = SocketSupport.ipv4(host, port: 0) else { return nil }
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard SocketSupport.bind(fd, to: interface) else { return nil }

        let packet = echoRequest()
        let start = DispatchTime.now().uptimeNanoseconds
        let deadline = SocketSupport.deadline(after: timeout)

        let sent = packet.withUnsafeBytes { bytes in
            withUnsafePointer(to: address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { target in
                    sendto(fd, bytes.baseAddress, bytes.count, 0, target,
                           socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == packet.count else { return nil }

        let capacity = 1024
        var buffer = [UInt8](repeating: 0, count: capacity)
        while SocketSupport.wait(fd, for: POLLIN, until: deadline) {
            let count = recv(fd, &buffer, capacity, 0)
            guard count > 0 else { return nil }
            if isReply(Array(buffer[0..<count]), to: packet) {
                return SocketSupport.milliseconds(since: start)
            }
        }
        return nil
    }

    static func echoRequest() -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: 16)
        packet[0] = 8
        for index in 4..<16 { packet[index] = UInt8.random(in: 0...255) }
        let sum = checksum(packet)
        packet[2] = UInt8(sum >> 8)
        packet[3] = UInt8(sum & 0xFF)
        return packet
    }

    /// macOS는 응답 앞에 IP 헤더를 붙여 줄 수 있다.
    static func isReply(_ data: [UInt8], to packet: [UInt8]) -> Bool {
        guard let first = data.first else { return false }
        let offset = first >> 4 == 4 ? Int(first & 0x0F) * 4 : 0
        guard data.count >= offset + packet.count, data[offset] == 0 else { return false }
        // 번호와 내용이 같으면 방금 보낸 요청의 응답
        return Array(data[(offset + 4)..<(offset + packet.count)]) == Array(packet[4...])
    }

    static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        for index in stride(from: 0, to: bytes.count - 1, by: 2) {
            sum += UInt32(bytes[index]) << 8 | UInt32(bytes[index + 1])
        }
        while sum >> 16 != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        return ~UInt16(sum)
    }
}
