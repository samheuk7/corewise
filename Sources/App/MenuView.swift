import SwiftUI

/// 메뉴바 팝업: 한눈에 보는 요약 + 자주 쓰는 조작
struct MenuView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 30, height: 30)
                VStack(alignment: .leading) {
                    Text("Corewise").font(.headline)
                    Text(Machine.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Circle().fill(model.daemonAlive ? .green : .orange).frame(width: 8, height: 8)
                Text(model.daemonAlive ? "제어 중" : "모니터링").font(.caption).foregroundStyle(.secondary)
            }

            let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)
            LazyVGrid(columns: cols, spacing: 6) {
                Tile(icon: "cpu", title: "CPU", value: Fmt.pct(model.cpu.total),
                     sub: model.cpuTemp.map { String(format: "%.0f°C", $0) } ?? "온도 --", history: model.cpuHistory.values, maxValue: 1, color: loadColor(model.cpu.total))
                Tile(icon: "memorychip", title: "RAM", value: Fmt.pct(model.memory.usedRatio), sub: Fmt.bytes(model.memory.used),
                     history: model.memHistory.values, maxValue: 1, color: model.memory.pressure >= 2 ? .orange : .purple)
                Tile(icon: "cube.transparent", title: "GPU", value: Fmt.pct(model.gpus.map(\.utilization).max() ?? 0),
                     sub: model.gpuTemp.map { String(format: "%.0f°C", $0) }, history: model.gpuHistory.values, maxValue: 1, color: .teal)
                Tile(icon: "fan", title: "팬", value: Metric.fanPercent(model.fans).map(Fmt.pct) ?? "없음",
                     sub: model.maxFanRPM.map { "\(Int($0)) RPM" }, history: model.fans.isEmpty ? [] : model.fanHistory.values, color: .blue)
                Tile(icon: model.battery.present ? Metric.batterySymbol(model.battery.percent, charging: model.battery.charging) : "powerplug",
                     title: "배터리", value: model.battery.present ? "\(model.battery.percent)%" : "전원", sub: batterySub,
                     ratio: model.battery.present ? Double(model.battery.percent) / 100 : nil, color: .green)
                Tile(icon: "internaldrive", title: "저장소", value: Fmt.pct(model.disk.usedRatio), sub: Fmt.bytes(model.disk.free) + " 여유",
                     ratio: model.disk.usedRatio, color: model.disk.usedRatio > 0.9 ? .red : .brown)
                Tile(icon: "arrow.down.circle", title: "다운로드", value: Fmt.shortRate(model.network.down) + "/s",
                     sub: model.network.localIP, history: model.downHistory.values, color: .indigo)
                Tile(icon: "arrow.up.circle", title: "업로드", value: Fmt.shortRate(model.network.up) + "/s",
                     sub: model.network.interface, history: model.upHistory.values, color: .pink)
            }

            Divider()
            if model.daemon?.turbo?.available != false {
                HStack(spacing: 4) {
                    Label("터보", systemImage: "bolt.fill").font(.caption).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
                    ForEach(TurboMode.allCases) { t in
                        Button { model.config.turbo = t } label: { Text(t.shortTitle).lineLimit(1).fixedSize().frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered).controlSize(.small)
                            .tint(model.config.turbo == t ? .orange : nil)
                    }
                }
            }
            HStack(spacing: 4) {
                Label("팬", systemImage: "fan").font(.caption).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
                ForEach([FanMode.system, .silent, .smart, .work, .performance]) { m in
                    Button { model.config.mode = m } label: { Text(m == .system ? "자동" : m.title).lineLimit(1).fixedSize().frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered).controlSize(.small)
                        .tint(model.config.mode == m ? .accentColor : nil)
                        .disabled(model.fans.isEmpty)
                }
            }
            if let d = model.daemon, model.daemonAlive {
                Text(statusLine(d)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            } else {
                Text("제어 데몬이 실행 중이 아닙니다. sudo ./install.sh로 설치하세요.").font(.caption).foregroundStyle(.orange)
            }

            Divider()
            HStack {
                Button { DashboardWindow.shared.show(model: model) } label: { Label("대시보드", systemImage: "square.grid.2x2") }
                Button { DashboardWindow.shared.show(model: model, page: .cleaner) } label: { Label("정리", systemImage: "sparkles") }
                Button { NSWorkspace.shared.open(SupportLinks.githubSponsors) } label: {
                    Label("후원", systemImage: "heart.fill").foregroundStyle(.pink)
                }
                Spacer()
                Button("종료") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 430)
    }

    func statusLine(_ d: DaemonStatus) -> String {
        var parts: [String] = []
        var fan = "팬: \(d.effectiveCurve)"
        if let demand = d.demand { fan += " \(Int(demand * 100))%" }
        parts.append(fan)
        if let t = d.turbo, t.available == true, let limited = t.limited {
            let want: Bool? = {
                switch model.config.turbo {
                case .system: return nil
                case .on: return false
                case .off: return true
                case .offOnBattery: return !model.battery.pluggedIn
                }
            }()
            let pending = t.message == nil && want != nil && want != limited
            parts.append("터보: " + (pending ? "전환 중…" : (limited ? "꺼짐" : "사용")))
        }
        if let b = d.battery { parts.append("배터리: " + b.reason) }
        return parts.joined(separator: " · ")
    }

    var batterySub: String? {
        let b = model.battery
        guard b.present else { return nil }
        if b.charging { return "충전 중" }
        if b.pluggedIn { return model.config.battery.limitEnabled ? "\(model.config.battery.limit)% 제한" : "전원 연결" }
        return b.timeRemaining.map { Fmt.minutes($0) } ?? "배터리 사용"
    }
}
