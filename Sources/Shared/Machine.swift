import Foundation
import IOKit

/// 실행 중인 Mac 식별 (모델/칩/아키텍처). 모든 Mac에서 동작.
enum Machine {
    static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    static let isAppleSilicon: Bool = {
        var v: Int32 = 0; var s = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &v, &s, nil, 0) == 0 && v == 1
    }()

    static let modelID: String = {
        if let m = sysctl("hw.model"), !m.isEmpty { return m }
        // Apple Silicon 일부 버전은 IORegistry에서 가져와야 함
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(svc) }
        if let d = IORegistryEntryCreateCFProperty(svc, "model" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Data {
            return String(decoding: d.prefix { $0 != 0 }, as: UTF8.self)
        }
        return "Mac"
    }()

    static let chip: String = sysctl("machdep.cpu.brand_string") ?? (isAppleSilicon ? "Apple Silicon" : "Intel")

    /// 칩별 쓰로틀링 특성 차이를 반영한 커브 온도 보정치(°C)
    static var curveOffset: Double { isAppleSilicon ? 8 : 0 }
    static var emergencyTemp: Double { isAppleSilicon ? 105 : 97 }
    /// 터보 부스트는 Intel CPU 기능. Apple Silicon에서는 터보 제어(저전력 모드 전환)를 하지 않음.
    static var supportsTurbo: Bool { !isAppleSilicon }

    static var summary: String { "\(modelID) · \(chip)" }

    /// 팬·충전 SMC 쓰기를 해도 되는지. Apple Silicon의 팬(Ftst/F*Md)·충전(CHTE/CH0B) 쓰기는 아직 실제
    /// 기기에서 시험하지 않았으므로 기본은 꺼 두고 모니터링만 한다. 직접 시험할 사람만 켠다:
    ///   sudo touch "/Library/Application Support/Corewise/apple-silicon-writes"
    /// (Intel Mac은 항상 허용. 비상 온도 보호는 쓰기를 하지 않을 때 macOS 자동 제어가 맡는다.)
    static func smcWritesAllowed(appleSilicon: Bool, optedIn: Bool) -> Bool { !appleSilicon || optedIn }
    static let appleSiliconOptIn = "/Library/Application Support/Corewise/apple-silicon-writes"
    static var smcWritesAllowed: Bool {
        smcWritesAllowed(appleSilicon: isAppleSilicon, optedIn: FileManager.default.fileExists(atPath: appleSiliconOptIn))
    }
}
