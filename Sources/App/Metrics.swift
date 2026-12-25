import Darwin
import Foundation
import IOKit

/// 그래프에 보여 줄 기간
enum GraphRange: String, CaseIterable, Identifiable {
    case recent, hour
    var id: String { rawValue }
    var title: String { self == .recent ? L("최근 2분") : L("최근 1시간") }
}

/// 최근 값 기록: 2초마다 2분, 10초 평균으로 1시간
struct History {
    private(set) var values: [Double] = []
    private(set) var hour: [Double] = []
    private static let recentCount = 60, hourCount = 360, group = 5
    private var sum = 0.0, fresh = 0, ticks = 0

    /// `fresh`: 이번에 새로 읽은 값인지. 창이 닫혀 있어 읽지 않은 값은 1시간 평균에 넣지 않음.
    mutating func add(_ v: Double, fresh isFresh: Bool = true) {
        values.append(v)
        if values.count > Self.recentCount { values.removeFirst() }
        if isFresh { sum += v; fresh += 1 }
        ticks += 1
        guard ticks == Self.group else { return }
        if fresh > 0 { hour.append(sum / Double(fresh)) } else if let last = hour.last { hour.append(last) }
        if hour.count > Self.hourCount { hour.removeFirst() }
        sum = 0; fresh = 0; ticks = 0
    }

    func points(_ range: GraphRange) -> [Double] { range == .recent ? values : hour }
}

// MARK: - CPU

struct CPUSnapshot { var total: Double; var user: Double; var system: Double; var cores: [Double] }

final class CPUSampler {
    private var prev: [[UInt32]] = []

    func sample() -> CPUSnapshot {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return CPUSnapshot(total: 0, user: 0, system: 0, cores: []) }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        let n = Int(count), s = Int(CPU_STATE_MAX)
        var now: [[UInt32]] = []
        for c in 0..<n { now.append((0..<s).map { UInt32(bitPattern: info[c * s + $0]) }) }
        defer { prev = now }
        guard prev.count == n else { return CPUSnapshot(total: 0, user: 0, system: 0, cores: Array(repeating: 0, count: n)) }
        var cores: [Double] = [], tu = 0.0, ts = 0.0, tt = 0.0
        for c in 0..<n {
            let d = (0..<s).map { Double(now[c][$0] &- prev[c][$0]) }
            let user = d[Int(CPU_STATE_USER)] + d[Int(CPU_STATE_NICE)], sys = d[Int(CPU_STATE_SYSTEM)]
            let total = d.reduce(0, +)
            cores.append(total > 0 ? (user + sys) / total : 0)
            tu += user; ts += sys; tt += total
        }
        return CPUSnapshot(total: tt > 0 ? (tu + ts) / tt : 0, user: tt > 0 ? tu / tt : 0, system: tt > 0 ? ts / tt : 0, cores: cores)
    }
}

// MARK: - 메모리

struct MemorySnapshot {
    var total: Double, used: Double, app: Double, wired: Double, compressed: Double, cached: Double
    var swapUsed: Double, swapTotal: Double
    var pressure: Int   // 1 정상, 2 경고, 4 위험
    var usedRatio: Double { total > 0 ? used / total : 0 }
}

enum MemorySampler {
    static func sample() -> MemorySnapshot {
        var total: UInt64 = 0; var sz = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &total, &sz, nil, 0)
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        _ = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        let page = Double(vm_kernel_page_size)
        let app = max(0, Double(vm.internal_page_count) - Double(vm.purgeable_count)) * page
        let wired = Double(vm.wire_count) * page
        let comp = Double(vm.compressor_page_count) * page
        let cached = (Double(vm.external_page_count) + Double(vm.purgeable_count)) * page
        var swap = xsw_usage(); var ssz = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &ssz, nil, 0)
        var level: Int32 = 1; var lsz = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &lsz, nil, 0)
        return MemorySnapshot(total: Double(total), used: app + wired + comp, app: app, wired: wired, compressed: comp,
                              cached: cached, swapUsed: Double(swap.xsu_used), swapTotal: Double(swap.xsu_total), pressure: Int(level))
    }
}

// MARK: - GPU

struct GPUSnapshot: Identifiable { var id: String { name }; var name: String; var utilization: Double }

enum GPUSampler {
    static func sample() -> [GPUSnapshot] {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        var out: [GPUSnapshot] = []
        while case let e = IOIteratorNext(it), e != 0 {
            defer { IOObjectRelease(e) }
            guard let stats = IORegistryEntryCreateCFProperty(e, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] else { continue }
            let util = (stats["Device Utilization %"] as? Int) ?? (stats["GPU Activity(%)"] as? Int) ?? 0
            var name = "GPU \(out.count + 1)"
            var parent: io_registry_entry_t = 0
            if IORegistryEntryGetParentEntry(e, kIOServicePlane, &parent) == KERN_SUCCESS {
                if let m = IORegistryEntryCreateCFProperty(parent, "model" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() {
                    if let d = m as? Data { name = String(decoding: d.prefix { $0 != 0 }, as: UTF8.self) }
                    else if let s = m as? String { name = s }
                }
                IOObjectRelease(parent)
            }
            if Machine.isAppleSilicon, name.hasPrefix("GPU") { name = "Apple GPU" }
            out.append(GPUSnapshot(name: name, utilization: Double(min(100, max(0, util))) / 100))
        }
        return out
    }
}

// MARK: - 디스크

struct DiskSnapshot { var total: Double; var free: Double; var readRate: Double; var writeRate: Double
    var usedRatio: Double { total > 0 ? (total - free) / total : 0 } }

final class DiskSampler {
    private var prev: (r: Double, w: Double, t: Date)?

    func sample() -> DiskSnapshot {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let total = Double(v?.volumeTotalCapacity ?? 0)
        let free = Double(v?.volumeAvailableCapacityForImportantUsage ?? 0)
        var r = 0.0, w = 0.0
        var it: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it) == KERN_SUCCESS {
            while case let e = IOIteratorNext(it), e != 0 {
                if let st = IORegistryEntryCreateCFProperty(e, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: Any] {
                    r += (st["Bytes (Read)"] as? Double) ?? Double(st["Bytes (Read)"] as? Int ?? 0)
                    w += (st["Bytes (Write)"] as? Double) ?? Double(st["Bytes (Write)"] as? Int ?? 0)
                }
                IOObjectRelease(e)
            }
            IOObjectRelease(it)
        }
        let now = Date()
        defer { prev = (r, w, now) }
        guard let p = prev else { return DiskSnapshot(total: total, free: free, readRate: 0, writeRate: 0) }
        let dt = max(0.1, now.timeIntervalSince(p.t))
        return DiskSnapshot(total: total, free: free, readRate: max(0, r - p.r) / dt, writeRate: max(0, w - p.w) / dt)
    }
}

// MARK: - 네트워크

struct NetworkSnapshot { var down: Double; var up: Double; var interface: String?; var localIP: String? }

final class NetworkSampler {
    private var prev: (i: UInt64, o: UInt64, t: Date)?
    private var accI: UInt64 = 0, accO: UInt64 = 0
    private var last32: [String: (UInt32, UInt32)] = [:]

    func sample() -> NetworkSnapshot {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return NetworkSnapshot(down: 0, up: 0) }
        defer { freeifaddrs(head) }
        var ip: String?, iface: String?
        var now32: [String: (UInt32, UInt32)] = [:]   // 빠진 어댑터는 잊어, 다시 꽂아 0부터 셀 때 속도가 튀지 않게 함
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let a = p {
            defer { p = a.pointee.ifa_next }
            let name = String(cString: a.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip"), let addr = a.pointee.ifa_addr else { continue }
            if addr.pointee.sa_family == UInt8(AF_LINK), let data = a.pointee.ifa_data {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                // 32비트 카운터 랩어라운드를 고려해 누적
                if let (pi, po) = last32[name] { accI += UInt64(d.ifi_ibytes &- pi); accO += UInt64(d.ifi_obytes &- po) }
                now32[name] = (d.ifi_ibytes, d.ifi_obytes)
            } else if addr.pointee.sa_family == UInt8(AF_INET), ip == nil {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    ip = String(cString: host); iface = name
                }
            }
        }
        last32 = now32
        let now = Date()
        defer { prev = (accI, accO, now) }
        guard let pr = prev else { return NetworkSnapshot(down: 0, up: 0, interface: iface, localIP: ip) }
        let dt = max(0.1, now.timeIntervalSince(pr.t))
        return NetworkSnapshot(down: Double(accI - pr.i) / dt, up: Double(accO - pr.o) / dt, interface: iface, localIP: ip)
    }
}

// MARK: - 프로세스 (현재 사용자 권한으로 볼 수 있는 프로세스)

struct ProcessUsage: Identifiable { var id: Int32 { pid }; var pid: Int32; var name: String; var cpu: Double; var memory: Double }

final class ProcessSampler {
    private var prev: [Int32: UInt64] = [:]
    private var prevTime = Date()
    private let timebase: Double = {
        var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom)
    }()

    func sample() -> [ProcessUsage] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [Int32](repeating: 0, count: Int(n) + 32)
        let got = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        let now = Date(), dt = max(0.1, now.timeIntervalSince(prevTime))
        var next: [Int32: UInt64] = [:], out: [ProcessUsage] = []
        for pid in pids.prefix(got) where pid > 0 {
            var ru = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &ru) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            }
            guard ok == 0 else { continue }
            let cpuTime = ru.ri_user_time + ru.ri_system_time
            next[pid] = cpuTime
            guard let p = prev[pid] else { continue }
            let pct = Double(cpuTime &- p) * timebase / 1e9 / dt
            var buf = [CChar](repeating: 0, count: 256)
            proc_name(pid, &buf, UInt32(buf.count))
            out.append(ProcessUsage(pid: pid, name: String(cString: buf), cpu: pct, memory: Double(ru.ri_phys_footprint)))
        }
        prev = next; prevTime = now
        return out
    }
}

// MARK: - 포맷

enum Fmt {
    /// 메모리 크기 (1GB = 1024MB, 활성 상태 보기와 같음)
    static func bytes(_ b: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .memory)
    }
    /// 파일과 저장 공간 크기 (1GB = 1000MB, Finder와 같음)
    static func size(_ b: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file)
    }
    static func rate(_ b: Double) -> String {
        b < 1000 ? "\(Int(b)) B/s" : ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file) + "/s"
    }
    /// 메뉴바용 짧은 속도 표기 (예: 820K, 12.4M)
    static func shortRate(_ b: Double) -> String {
        switch b {
        case ..<1000: return "0K"
        case ..<1_000_000: return "\(Int(b / 1000))K"
        case ..<100_000_000: return String(format: "%.1fM", b / 1_000_000)
        default: return "\(Int(b / 1_000_000))M"
        }
    }
    static func pct(_ r: Double) -> String { "\(Int((r * 100).rounded()))%" }
    static func minutes(_ m: Int) -> String { m >= 60 ? L("\(m / 60)시간 \(m % 60)분") : L("\(m)분") }
}
