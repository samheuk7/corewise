import AppKit
import CoreGraphics
import CSMC

/// 외부 모니터 밝기 제어 + 내장 디스플레이 밝기 동기화
struct DisplayEntry: Identifiable, Equatable {
    var id: CGDirectDisplayID
    var name: String
    var builtin: Bool
    var externalIndex: Int
    var ddc: Bool            // DDC/CI 응답 여부
    var brightness: Double   // 0~1
    var maxValue: Double = 100
}

@MainActor
final class DisplayManager: ObservableObject {
    static let shared = DisplayManager()
    @Published var displays: [DisplayEntry] = []
    @Published var builtinBrightness: Double?
    @Published var syncEnabled: Bool = UserDefaults.standard.object(forKey: "display.sync") as? Bool ?? false {
        didSet { UserDefaults.standard.set(syncEnabled, forKey: "display.sync"); lastSynced = nil }
    }
    /// 동기화 시 외부 모니터 밝기 보정 (−0.5 ~ +0.5)
    @Published var syncOffset: Double = UserDefaults.standard.double(forKey: "display.offset") {
        didSet { UserDefaults.standard.set(syncOffset, forKey: "display.offset"); lastSynced = nil }
    }
    private var lastSynced: Double?
    private var timer: Timer?
    private var gammaApplied = Set<CGDirectDisplayID>()
    private let queue = DispatchQueue(label: "ddc")

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private let getBrightness: GetBrightness? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let s = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(s, to: GetBrightness.self)
    }()

    func start() {
        reload()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in DisplayManager.shared.reload() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in DisplayManager.shared.syncTick() }
        }
    }

    func reload() {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        var ext = 0
        var list: [DisplayEntry] = []
        for id in ids.prefix(Int(n)) where CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay {
            let builtin = CGDisplayIsBuiltin(id) != 0
            let screen = NSScreen.screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
            }
            let name = screen?.localizedName ?? (builtin ? L("내장 디스플레이") : L("외부 모니터"))
            let old = displays.first { $0.id == id }
            list.append(DisplayEntry(id: id, name: name, builtin: builtin, externalIndex: builtin ? -1 : ext,
                                     ddc: old?.ddc ?? false, brightness: old?.brightness ?? 1, maxValue: old?.maxValue ?? 100))
            if !builtin { ext += 1 }
        }
        displays = list
        lastSynced = nil
        // DDC 지원 여부와 현재 밝기를 백그라운드에서 조회
        for d in list where !d.builtin && !d.ddc {
            queue.async {
                var cur: UInt16 = 0, mx: UInt16 = 0
                let ok = ddc_read(d.id, Int32(d.externalIndex), 0x10, &cur, &mx)
                DispatchQueue.main.async {
                    guard let i = self.displays.firstIndex(where: { $0.id == d.id }) else { return }
                    self.displays[i].ddc = ok
                    // 확인하는 사이에 소프트웨어 감광이 걸렸을 수 있으므로 다음 동기화 때 DDC로 다시 맞춘다.
                    if ok { self.lastSynced = nil }
                    if ok, mx > 0 { self.displays[i].maxValue = Double(mx); self.displays[i].brightness = Double(cur) / Double(mx) }
                }
            }
        }
    }

    func readBuiltin() -> Double? {
        guard let get = getBrightness, let b = displays.first(where: \.builtin) else { return nil }
        var v: Float = 0
        return get(b.id, &v) == 0 ? Double(v) : nil
    }

    func syncTick() {
        // 동기화할 외부 모니터가 없고 창도 닫혀 있으면 밝기를 읽을 필요가 없음
        let needSync = syncEnabled && displays.contains { !$0.builtin }
        guard needSync || UIVisibility.anyWindowOpen else { return }
        builtinBrightness = readBuiltin()
        guard syncEnabled, let b = builtinBrightness else { return }
        let target = min(1, max(0, b + syncOffset))
        if let l = lastSynced, abs(l - target) < 0.02 { return }
        lastSynced = target
        for d in displays where !d.builtin { set(d.id, target) }
    }

    /// 밝기 설정: DDC 우선, 미지원이면 감마로 소프트웨어 감광
    func set(_ id: CGDirectDisplayID, _ value: Double) {
        guard let i = displays.firstIndex(where: { $0.id == id }) else { return }
        displays[i].brightness = value
        let d = displays[i]
        if d.ddc {
            let raw = UInt16((value * d.maxValue).rounded())
            queue.async { _ = ddc_write(d.id, Int32(d.externalIndex), 0x10, raw) }
            if gammaApplied.contains(id) {
                gammaApplied.remove(id)
                // 복원은 모든 디스플레이에 적용되므로, 다른 화면의 소프트웨어 감광은 다시 걸어 줌
                CGDisplayRestoreColorSyncSettings()
                for other in displays where gammaApplied.contains(other.id) { applyGamma(other.id, other.brightness) }
            }
        } else if !d.builtin {
            applyGamma(id, value)
        }
    }

    private func applyGamma(_ id: CGDirectDisplayID, _ value: Double) {
        let g = Float(0.25 + 0.75 * value)   // 완전히 꺼지지 않게 하한 25%
        CGSetDisplayTransferByFormula(id, 0, g, 1, 0, g, 1, 0, g, 1)
        gammaApplied.insert(id)
    }

    func restore() { if !gammaApplied.isEmpty { CGDisplayRestoreColorSyncSettings() } }
}
