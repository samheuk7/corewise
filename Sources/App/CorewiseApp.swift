import SwiftUI

/// 메뉴바 항목: 기능별 아이콘 + 값(대부분 %)
struct BarItem: Hashable {
    var symbol: String
    var value: String
    /// 가장 긴 값 기준 고정 폭 → 숫자가 바뀌어도 메뉴바가 흔들리지 않음
    var widest: String = "100%"
    /// 아이콘 오른쪽에 붙는 짧은 글자 라벨 (CPU / RAM / GPU)
    var text: String? = nil
}

enum Metric {
    static func batterySymbol(_ p: Int, charging: Bool) -> String {
        if charging { return "battery.100percent.bolt" }
        switch p {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    static func fanPercent(_ fans: [FanInfo]) -> Double? {
        fans.isEmpty ? nil : fans.map(\.percent).max()
    }
}

struct BarLabelView: View {
    var items: [BarItem]
    var body: some View {
        HStack(spacing: 7) {
            ForEach(items, id: \.self) { i in
                HStack(spacing: 2) {
                    if let t = i.text {
                        // 글자까지 있어 폭이 늘지 않도록 아이콘을 조금 작게
                        iconImage(i.symbol, width: 14).font(.system(size: 10, weight: .medium))
                        Text(t).font(.system(size: 9, weight: .bold)).baselineOffset(0.5)
                    } else {
                        Image(systemName: i.symbol).font(.system(size: 11.5, weight: .medium))
                    }
                    ZStack(alignment: .trailing) {
                        Text(i.widest).hidden()
                        Text(i.value)
                    }
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                }
            }
        }
        .foregroundStyle(.black)
        .fixedSize()
        .padding(.vertical, 1)
    }
}

/// 메뉴바에 처음 보여 줄 항목. 노치가 있는 Mac에서 가려지지 않도록 꼭 필요한 것만 켜 둠.
enum BarDefaults {
    static let cpu = true, temp = true, fan = true
    static let mem = false, gpu = false, disk = false, net = false, battery = false
}

@main
struct CorewiseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared
    @StateObject private var internet = InternetMonitor.shared
    @AppStorage("bar.cpu") var barCPU = BarDefaults.cpu
    @AppStorage("bar.mem") var barMem = BarDefaults.mem
    @AppStorage("bar.gpu") var barGPU = BarDefaults.gpu
    @AppStorage("bar.temp") var barTemp = BarDefaults.temp
    @AppStorage("bar.fan") var barFan = BarDefaults.fan
    @AppStorage("bar.disk") var barDisk = BarDefaults.disk
    @AppStorage("bar.net") var barNet = BarDefaults.net
    @AppStorage("bar.battery") var barBattery = BarDefaults.battery

    init() { FirstRun.prepare() }

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: model)
        } label: {
            Image(nsImage: labelImage)
                .accessibilityLabel(accessibilitySummary)
        }
        .menuBarExtraStyle(.window)
    }

    var items: [BarItem] {
        var out: [BarItem] = []
        // 인터넷 감시가 켜져 있고 끊겼을 때만 맨 앞에 표시
        if internet.current?.cause.affectsInternet == true { out.append(BarItem(symbol: "wifi.exclamationmark", value: L("끊김"), widest: L("끊김"))) }
        if barCPU { out.append(BarItem(symbol: "cpu", value: Fmt.pct(model.cpu.total), text: "CPU")) }
        if barMem { out.append(BarItem(symbol: "memorychip", value: Fmt.pct(model.memory.usedRatio), text: "RAM")) }
        if barGPU { out.append(BarItem(symbol: GPUIcon.name, value: Fmt.pct(model.gpus.map(\.utilization).max() ?? 0), text: "GPU")) }
        if barTemp, let t = model.cpuTemp { out.append(BarItem(symbol: "thermometer.medium", value: String(format: "%.0f°", t), widest: "100°")) }
        if barFan, let f = Metric.fanPercent(model.fans) { out.append(BarItem(symbol: "fan", value: Fmt.pct(f))) }
        if barDisk { out.append(BarItem(symbol: "internaldrive", value: Fmt.pct(model.disk.usedRatio))) }
        if barNet {
            out.append(BarItem(symbol: "arrow.down", value: Fmt.shortRate(model.network.down), widest: "99.9M"))
            out.append(BarItem(symbol: "arrow.up", value: Fmt.shortRate(model.network.up), widest: "99.9M"))
        }
        if barBattery, model.battery.present {
            out.append(BarItem(symbol: Metric.batterySymbol(model.battery.percent, charging: model.battery.charging),
                               value: "\(model.battery.percent)%"))
        }
        if out.isEmpty { out.append(BarItem(symbol: "gauge.with.dots.needle.67percent", value: "")) }
        return out
    }

    /// 메뉴바 그림은 글자가 아니라 이미지라서, VoiceOver에는 같은 값을 문장으로 읽어 줌
    var accessibilitySummary: String {
        func name(_ i: BarItem) -> String {
            if let t = i.text { return t }
            switch i.symbol {
            case "wifi.exclamationmark": return L("인터넷")
            case "thermometer.medium": return L("CPU 온도")
            case "fan": return L("팬")
            case "internaldrive": return L("디스크 사용")
            case "arrow.down": return L("받기")
            case "arrow.up": return L("보내기")
            default: return i.symbol.hasPrefix("battery") ? L("배터리") : ""
            }
        }
        let parts = items.map { i in [name(i), i.value].filter { !$0.isEmpty }.joined(separator: " ") }.filter { !$0.isEmpty }
        return (["Corewise"] + parts).joined(separator: ", ")
    }

    /// 템플릿 이미지로 렌더링 → 메뉴바 밝은/어두운 모드에 자동 대응
    @MainActor var labelImage: NSImage {
        let r = ImageRenderer(content: BarLabelView(items: items))
        r.scale = NSScreen.main?.backingScaleFactor ?? 2
        let img = r.nsImage ?? NSImage(systemSymbolName: "gauge.with.dots.needle.67percent", accessibilityDescription: "Corewise")!
        img.isTemplate = true
        return img
    }
}
