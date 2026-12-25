import Foundation
import CSMC

enum SMCError: Error, CustomStringConvertible {
    case open(Int32), read(String, Int32), write(String, Int32), unsupportedType(String, String)
    var description: String {
        switch self {
        case .open(let c): return "AppleSMC 연결 실패 (\(c))"
        case .read(let k, let c): return "\(k) 읽기 실패 (\(c))"
        case .write(let k, let c): return c == Int32(bitPattern: 0xE00002C1) ? "\(k) 쓰기 권한 없음 (root 필요)" : "\(k) 쓰기 실패 (\(c))"
        case .unsupportedType(let k, let t): return "\(k) 타입 미지원 '\(t)'"
        }
    }
}

/// AppleSMC 래퍼. 읽기는 일반 권한, 쓰기는 root 필요.
final class SMC {
    static let shared = SMC()
    private let lock = NSLock()
    private var typeCache: [String: String] = [:]

    func open() throws {
        let r = smc_open()
        if r != 0 { throw SMCError.open(r) }
    }

    func raw(_ key: String) -> (type: String, bytes: [UInt8])? {
        lock.lock(); defer { lock.unlock() }
        var v = smc_val_t()
        guard smc_read(key, &v) == 0 else { return nil }
        let type = withUnsafeBytes(of: v.type) { String(decoding: $0.prefix(4), as: UTF8.self) }
        let bytes = withUnsafeBytes(of: v.bytes) { Array($0.prefix(Int(v.size))) }
        typeCache[key] = type
        return (type, bytes)
    }

    func exists(_ key: String) -> Bool { raw(key) != nil }

    func double(_ key: String) -> Double? {
        guard let (type, b) = raw(key) else { return nil }
        return SMC.decode(type: type, bytes: b)
    }

    static func decode(type: String, bytes b: [UInt8]) -> Double? {
        func be(_ n: Int) -> UInt64 { b.prefix(n).reduce(0) { $0 << 8 | UInt64($1) } }
        switch type {
        case "flt ": guard b.count >= 4 else { return nil }
            return Double(b.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
        case "sp78": guard b.count >= 2 else { return nil }; return Double(Int16(bitPattern: UInt16(be(2)))) / 256
        case "sp87": guard b.count >= 2 else { return nil }; return Double(Int16(bitPattern: UInt16(be(2)))) / 128
        case "sp96": guard b.count >= 2 else { return nil }; return Double(Int16(bitPattern: UInt16(be(2)))) / 64
        case "fpe2": guard b.count >= 2 else { return nil }; return Double(be(2)) / 4
        case "fp88": guard b.count >= 2 else { return nil }; return Double(be(2)) / 256
        case "ui8 ", "flag": guard b.count >= 1 else { return nil }; return Double(b[0])
        case "ui16": guard b.count >= 2 else { return nil }; return Double(be(2))
        case "ui32": guard b.count >= 4 else { return nil }; return Double(be(4))
        default: return nil
        }
    }

    func write(_ key: String, _ value: Double) throws {
        guard let (type, _) = raw(key) else { throw SMCError.read(key, -1) }
        let bytes: [UInt8]
        switch type {
        case "flt ": bytes = withUnsafeBytes(of: Float(value)) { Array($0) }
        case "fpe2": let v = UInt16(max(0, min(16383, value)) * 4); bytes = [UInt8(v >> 8), UInt8(v & 0xff)]
        case "ui8 ", "flag": bytes = [UInt8(max(0, min(255, value)))]
        case "ui16": let v = UInt16(max(0, min(65535, value))); bytes = [UInt8(v >> 8), UInt8(v & 0xff)]
        default: throw SMCError.unsupportedType(key, type)
        }
        try writeBytes(key, bytes)
    }

    func writeBytes(_ key: String, _ bytes: [UInt8]) throws {
        lock.lock(); defer { lock.unlock() }
        let r = bytes.withUnsafeBufferPointer { smc_write(key, $0.baseAddress, UInt32($0.count)) }
        if r != 0 { throw SMCError.write(key, r) }
    }

    func allKeys() -> [String] {
        lock.lock(); defer { lock.unlock() }
        let n = smc_key_count()
        var keys: [String] = []
        keys.reserveCapacity(Int(n))
        var buf = [CChar](repeating: 0, count: 5)
        for i in 0..<n where smc_key_at(i, &buf) == 0 {
            keys.append(String(decoding: buf.prefix(4).map { UInt8(bitPattern: $0) }, as: UTF8.self))
        }
        return keys
    }
}

extension SMC {
    /// 프로세스 종료 시 모든 팬을 자동 모드로 되돌리는 안전망.
    /// `keepLimit`: 하드웨어가 지키는 충전 한도(Intel)는 남겨 둠. 제거할 때는 false로 전부 되돌림.
    func open_restore(keepLimit: Bool = true) {
        guard Machine.smcWritesAllowed else { return }   // 쓰기가 꺼진 Mac에서는 되돌릴 것도 없음
        let n = Int(double("FNum") ?? 0)
        for i in 0..<n where exists("F\(i)Md") { try? write("F\(i)Md", 0) }
        if exists("FS! ") { try? writeBytes("FS! ", [0, 0]) }
        if Machine.isAppleSilicon, exists("Ftst") { try? write("Ftst", 0) }
        ChargeControl.restoreDefaults(keepLimit: keepLimit)   // 데몬이 죽어도 충전이 막힌 채로 남지 않게
    }
}
