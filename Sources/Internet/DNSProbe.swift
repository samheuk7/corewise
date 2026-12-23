import Darwin
import Foundation

/// 시스템 캐시를 거치지 않고 DNS 서버에 직접 물어본다.
enum DNSProbe {
    static func query(name: String, servers: [String], timeout: TimeInterval) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            for server in servers {
                group.addTask {
                    await SocketSupport.run { ask(server, name: name, timeout: timeout) }
                }
            }
            var answered = false
            for await result in group where result { answered = true }
            return answered
        }
    }

    private static func ask(_ server: String, name: String, timeout: TimeInterval) -> Bool {
        var hints = addrinfo()
        hints.ai_flags = AI_NUMERICHOST
        hints.ai_socktype = SOCK_DGRAM
        var info: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(server, "53", &hints, &info) == 0, let target = info else { return false }
        defer { freeaddrinfo(target) }

        let fd = socket(target.pointee.ai_family, SOCK_DGRAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        guard Darwin.connect(fd, target.pointee.ai_addr, target.pointee.ai_addrlen) == 0 else { return false }

        let request = queryBytes(name: name, id: UInt16.random(in: 0...UInt16.max))
        guard send(fd, request, request.count, 0) == request.count else { return false }

        let capacity = 1500
        var buffer = [UInt8](repeating: 0, count: capacity)
        let deadline = SocketSupport.deadline(after: timeout)
        while SocketSupport.wait(fd, for: POLLIN, until: deadline) {
            let count = recv(fd, &buffer, capacity, 0)
            guard count > 0 else { return false }
            if count >= 12, buffer[0] == request[0], buffer[1] == request[1] {
                let isResponse = buffer[2] & 0x80 != 0
                let noError = buffer[3] & 0x0F == 0
                return isResponse && noError
            }
        }
        return false
    }

    static func queryBytes(name: String, id: UInt16) -> [UInt8] {
        var bytes: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]
        for label in name.split(separator: ".") {
            bytes.append(UInt8(label.utf8.count))
            bytes.append(contentsOf: label.utf8)
        }
        bytes.append(contentsOf: [0, 0, 1, 0, 1])
        return bytes
    }
}
