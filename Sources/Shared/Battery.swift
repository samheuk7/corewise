import Foundation
import IOKit
import IOKit.ps

/// 배터리 상태 (IOKit AppleSmartBattery + IOPowerSources). 일반 권한으로 읽기 가능.
struct BatteryInfo: Codable, Equatable {
    var present: Bool
    var percent: Int                // 실제 용량 기준 (현재 mAh / 완충 mAh)
    var systemPercent: Int? = nil   // macOS가 표시하는 보정된 %
    var currentMAh: Int? = nil
    var fullMAh: Int? = nil
    var pluggedIn: Bool
    var charging: Bool
    var fullyCharged: Bool
    var cycleCount: Int?
    var healthPercent: Double?      // 현재 최대 용량 / 설계 용량
    var condition: String?
    var temperature: Double?
    var watts: Double?              // + 충전 / − 방전
    var adapterWatts: Int?
    var timeRemaining: Int?         // 분

    static let none = BatteryInfo(present: false, percent: 0, pluggedIn: true, charging: false, fullyCharged: false)

    static func read() -> BatteryInfo {
        var info = BatteryInfo.none
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                      d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
                info.present = true
                let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
                let mx = d[kIOPSMaxCapacityKey] as? Int ?? 100
                info.percent = mx > 0 ? Int((Double(cur) / Double(mx) * 100).rounded()) : cur
                info.pluggedIn = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
                info.charging = d[kIOPSIsChargingKey] as? Bool ?? false
                info.fullyCharged = d[kIOPSIsChargedKey] as? Bool ?? false
                info.condition = d["BatteryHealth"] as? String
                let t = info.charging ? d[kIOPSTimeToFullChargeKey] as? Int : d[kIOPSTimeToEmptyKey] as? Int
                if let t, t > 0 { info.timeRemaining = t }
            }
        }
        guard info.present else { return info }
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        defer { IOObjectRelease(svc) }
        guard svc != 0 else { return info }
        func prop(_ k: String) -> Any? {
            IORegistryEntryCreateCFProperty(svc, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        info.cycleCount = prop("CycleCount") as? Int
        let design = prop("DesignCapacity") as? Int
        let rawMax = (prop("AppleRawMaxCapacity") as? Int) ?? (prop("NominalChargeCapacity") as? Int)
        if let design, let rawMax, design > 0 { info.healthPercent = Double(rawMax) / Double(design) * 100 }
        if let t = prop("Temperature") as? Int { info.temperature = Double(t) / 100 }
        // 실제 충전량: 원시 현재 용량 / 원시 완충 용량 (macOS 표시값은 상단을 100%로 보정함)
        info.systemPercent = info.percent
        let rawCur = (prop("AppleRawCurrentCapacity") as? Int) ?? (prop("CurrentCapacity") as? Int)
        let rawFull = rawMax ?? (prop("MaxCapacity") as? Int)
        if let rawCur, let rawFull, rawFull > 100, rawCur <= rawFull + 50 {
            info.currentMAh = rawCur; info.fullMAh = rawFull
            info.percent = min(100, max(0, Int((Double(rawCur) / Double(rawFull) * 100).rounded(.down))))
        }
        if let mv = prop("Voltage") as? Int, let ma = prop("InstantAmperage") as? Int ?? prop("Amperage") as? Int {
            let amps = Int16(truncatingIfNeeded: ma)
            info.watts = Double(mv) * Double(amps) / 1_000_000
            // 실제로 전류가 들어가고 있을 때만 '충전 중'
            if info.pluggedIn { info.charging = amps > 20 }
        }
        if let a = prop("AdapterDetails") as? [String: Any], let w = a["Watts"] as? Int, w > 0 { info.adapterWatts = w }
        return info
    }
}

/// SMC 충전 제어. Intel(CH0B/CH0C, CH0I) · Apple Silicon(CHTE 또는 CH0B/CH0C, CHIE) 자동 감지. root 필요.
enum ChargeControl {
    enum Method: String, Codable { case chte, ch0b, bclm, none }

    static var method: Method {
        let s = SMC.shared
        // Intel은 한도를 하드웨어에 저장하는 BCLM을 먼저 씀 (잠자기·종료 중에도 한도가 지켜짐)
        if !Machine.isAppleSilicon, s.exists("BCLM") { return .bclm }
        if s.exists("CHTE") { return .chte }
        if s.exists("CH0B") { return .ch0b }
        if s.exists("BCLM") { return .bclm }
        return .none
    }

    static var canDischarge: Bool { SMC.shared.exists("CHIE") || SMC.shared.exists("CH0I") }

    private static func setKey(_ key: String, on: Bool, onByte: UInt8) throws {
        guard let (_, b) = SMC.shared.raw(key) else { return }
        var bytes = [UInt8](repeating: 0, count: b.count)
        if on, !bytes.isEmpty { bytes[0] = onByte }
        try SMC.shared.writeBytes(key, bytes)
    }

    /// 충전 허용/차단 (어댑터 전원으로는 계속 동작). BCLM은 차단이 없고 한도만 있으므로 setHardwareLimit을 씀.
    static func setCharging(_ allow: Bool) throws {
        switch method {
        case .chte: try setKey("CHTE", on: !allow, onByte: 0x01)
        case .ch0b:
            try setKey("CH0B", on: !allow, onByte: 0x02)
            if SMC.shared.exists("CH0C") { try setKey("CH0C", on: !allow, onByte: 0x02) }
        case .bclm, .none: break
        }
    }

    /// 하드웨어에 저장된 충전 한도 (BCLM). 이미 같은 값이면 쓰지 않음.
    static func setHardwareLimit(_ percent: Int) throws {
        if let now = SMC.shared.double("BCLM"), Int(now) == percent { return }
        try SMC.shared.write("BCLM", Double(percent))
    }

    /// 1.3.2까지는 CH0B와 BCLM이 둘 다 있는 Intel Mac에서 CH0B로 충전을 막았으므로, 막힌 채 남아 있으면 풀어 줌.
    static func clearLegacyBlock() {
        guard method == .bclm else { return }
        for key in ["CH0B", "CH0C"] where SMC.shared.raw(key)?.bytes.contains(where: { $0 != 0 }) == true {
            try? setKey(key, on: false, onByte: 0)
        }
    }

    /// 데몬이 끝날 때 하드웨어에 남겨 둘 충전 한도. 데몬이 한도를 정한 뒤에 채워짐.
    static var limitAfterExit: Int?

    /// 어댑터 연결 상태에서 배터리로 강제 방전 (제한치보다 높을 때 끌어내리기)
    static func setDischarge(_ on: Bool) throws {
        if SMC.shared.exists("CHIE") { try setKey("CHIE", on: on, onByte: 0x08) }
        else if SMC.shared.exists("CH0I") { try setKey("CH0I", on: on, onByte: 0x01) }
    }

    /// 충전을 macOS 기본 동작으로 되돌림.
    /// `keepLimit`: 하드웨어가 지키는 한도는 남겨, Mac을 끄거나 데몬이 쉬는 동안에도 한도가 유지되게 함.
    static func restoreDefaults(keepLimit: Bool = false) {
        try? setDischarge(false)
        try? setCharging(true)
        // 데몬이 아직 한도를 정하지 않았으면(시작 직후 종료) 저장된 한도를 건드리지 않음
        if method == .bclm, let limit = keepLimit ? limitAfterExit : 100 { try? setHardwareLimit(limit) }
    }
}
