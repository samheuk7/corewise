import ServiceManagement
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
                Text(model.daemonAlive ? L("제어 중") : L("모니터링")).font(.caption).foregroundStyle(.secondary)
            }

            let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)
            LazyVGrid(columns: cols, spacing: 6) {
                Tile(icon: "cpu", title: "CPU", value: Fmt.pct(model.cpu.total),
                     sub: model.cpuTemp.map { String(format: "%.0f°C", $0) } ?? L("온도 --"), history: model.cpuHistory.values, maxValue: 1, color: loadColor(model.cpu.total))
                Tile(icon: "memorychip", title: "RAM", value: Fmt.pct(model.memory.usedRatio), sub: Fmt.bytes(model.memory.used),
                     history: model.memHistory.values, maxValue: 1, color: model.memory.pressure >= 2 ? .orange : .purple)
                Tile(icon: GPUIcon.name, title: "GPU", value: Fmt.pct(model.gpus.map(\.utilization).max() ?? 0),
                     sub: model.gpuTemp.map { String(format: "%.0f°C", $0) }, history: model.gpuHistory.values, maxValue: 1, color: .blue)
                Tile(icon: "fan", title: L("팬"), value: Metric.fanPercent(model.fans).map(Fmt.pct) ?? L("없음"),
                     sub: model.maxFanRPM.map { "\(Int($0)) RPM" }, history: model.fans.isEmpty ? [] : model.fanHistory.values, color: .blue)
                Tile(icon: model.battery.present ? Metric.batterySymbol(model.battery.percent, charging: model.battery.charging) : "powerplug",
                     title: L("배터리"), value: model.battery.present ? "\(model.battery.percent)%" : L("전원"), sub: batterySub,
                     ratio: model.battery.present ? Double(model.battery.percent) / 100 : nil, color: .green)
                Tile(icon: "internaldrive", title: L("저장소"), value: Fmt.pct(model.disk.usedRatio), sub: Fmt.size(model.disk.free) + L(" 여유"),
                     ratio: model.disk.usedRatio, color: model.disk.usedRatio > 0.9 ? .red : .brown)
                Tile(icon: "arrow.down.circle", title: L("다운로드"), value: Fmt.shortRate(model.network.down) + "/s",
                     sub: model.network.localIP, history: model.downHistory.values, color: .indigo)
                Tile(icon: "arrow.up.circle", title: L("업로드"), value: Fmt.shortRate(model.network.up) + "/s",
                     sub: model.network.interface, history: model.upHistory.values, color: .pink)
            }

            Divider()
            // 터보는 Intel Mac에서, 데몬이 커널 확장을 쓸 수 없다고 알리지 않은 경우에만
            if Machine.supportsTurbo && model.daemon?.turbo?.available != false { turboRow }
            HStack(spacing: 4) {
                Label(L("팬"), systemImage: "fan").font(.caption).foregroundStyle(.secondary).frame(width: labelWidth, alignment: .leading)
                ForEach([FanMode.system, .silent, .smart, .work, .performance]) { m in
                    Button { model.config.mode = m } label: { Text(m == .system ? L("자동") : T(m.title)).lineLimit(1).fixedSize().frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered).controlSize(.small)
                        .tint(model.config.mode == m ? .accentColor : nil)
                        .disabled(model.fans.isEmpty)
                }
            }
            if model.battery.present { chargeLimitRow }
            if let d = model.daemon, model.daemonAlive {
                Text(statusLine(d)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            switch model.daemonNotice {
            case .none: EmptyView()
            case .waiting: Text(L("제어 데몬이 시작되기를 기다리는 중입니다…")).font(.caption).foregroundStyle(.secondary)
            case .install: daemonActionRow(L("팬·충전 제어 데몬이 설치돼 있지 않습니다."), button: L("설치"), warning: true)
            case .reinstall: daemonActionRow(L("제어 데몬이 실행 중이 아닙니다."), button: L("다시 설치"), warning: true)
            case .blocked: daemonBlockedRow
            case .update: daemonActionRow(L("새 버전의 제어 데몬이 있습니다."), button: L("업데이트"), warning: false)
            }
            if let error = model.daemonInstallError {
                Text(error).font(.caption2).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if let error = model.configSaveError {
                Label(error, systemImage: "lock").font(.caption2).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            UpdateRow()
            InternetMenuSection(model: model)

            Divider()
            HStack {
                Button { DashboardWindow.shared.show(model: model) } label: { Label(L("대시보드"), systemImage: "square.grid.2x2") }
                Button { DashboardWindow.shared.show(model: model, page: .cleaner) } label: { Label(L("정리"), systemImage: "sparkles") }
                Button { NSWorkspace.shared.open(SupportLinks.githubSponsors) } label: {
                    Label(L("후원"), systemImage: "heart.fill").foregroundStyle(.pink)
                }
                Spacer()
                Button(L("종료")) { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 430)
        // 창이 닫혀 있는 동안 줄여 읽던 값(프로세스·전체 센서 등)을 열리자마자 채움 (창이 보이게 된 다음 차례에)
        .onAppear { DispatchQueue.main.async { model.refreshDaemonBlocked(); model.refresh() } }
    }

    private let labelWidth: CGFloat = 58

    /// 데몬 설치·업데이트 안내 줄. 버튼을 누르면 macOS 관리자 암호 창이 뜸.
    func daemonActionRow(_ message: String, button: String, warning: Bool) -> some View {
        HStack(spacing: 6) {
            Text(message).font(.caption).foregroundStyle(warning ? Color.orange : Color.secondary)
            Spacer()
            Button(button) { model.installDaemon() }
                .controlSize(.small)
                .help(L("관리자 암호를 입력하면 팬·충전 제어 데몬을 설치합니다"))
        }
    }

    /// macOS 설정에서 데몬의 백그라운드 실행이 꺼져 있을 때. 다시 설치해도 풀리지 않으므로 설정을 열어 줌.
    private var daemonBlockedRow: some View {
        HStack(spacing: 6) {
            Text(L("macOS 설정에서 제어 데몬이 꺼져 있어 재부팅하면 시작되지 않습니다. 로그인 항목 설정의 백그라운드 목록에서 Corewise(또는 개발자 이름)를 켜세요."))
                .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(L("설정 열기")) { SMAppService.openSystemSettingsLoginItems() }.controlSize(.small)
        }
    }

    /// 터보 부스트 (Intel Mac만)
    private var turboRow: some View {
        HStack(spacing: 4) {
            Label(L("터보"), systemImage: "bolt.fill").font(.caption).foregroundStyle(.secondary).frame(width: labelWidth, alignment: .leading)
            ForEach(TurboMode.allCases) { t in
                Button { model.config.turbo = t } label: { Text(T(t.shortTitle)).lineLimit(1).fixedSize().frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).controlSize(.small)
                    .tint(model.config.turbo == t ? .orange : nil)
            }
        }
    }

    /// 충전 한도: 켜고 끄기 + 50~100% (5% 단위). 대시보드의 배터리 설정과 같은 값.
    private var chargeLimitRow: some View {
        let unsupported = model.daemonAlive && model.daemon?.battery?.method == "none"
        let enabled = model.config.battery.limitEnabled && !unsupported
        return HStack(spacing: 6) {
            Label(L("충전"), systemImage: "battery.75").font(.caption).foregroundStyle(.secondary).frame(width: labelWidth, alignment: .leading)
            Toggle(L("충전 한도"), isOn: $model.config.battery.limitEnabled)
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                .disabled(unsupported)
            Slider(value: Binding(get: { Double(model.config.battery.limit) },
                                  set: { model.config.battery.limit = Int($0) }), in: 50...100, step: 5)
                .controlSize(.small)
                .disabled(!enabled)
            Text(enabled ? "\(model.config.battery.limit)%" : L("끔"))
                .font(.caption).monospacedDigit().frame(width: 36, alignment: .trailing)
                .foregroundStyle(enabled ? .primary : .secondary)
        }
        .help(unsupported ? L("이 Mac은 충전 제어를 지원하지 않습니다.")
                          : L("충전 한도: 배터리가 이 비율에 닿으면 충전을 멈추고 전원으로만 동작합니다.")
                              + (model.daemon?.battery?.method == ChargeControl.Method.bclm.rawValue ? "" : L(" 한도보다 \(model.config.battery.sailing)% 낮아지면 다시 충전합니다.")))
    }

    func statusLine(_ d: DaemonStatus) -> String {
        var parts: [String] = []
        var fan = L("팬: \(T(d.effectiveCurve))")
        if let demand = d.demand { fan += " \(Int(demand * 100))%" }
        parts.append(fan)
        if let t = d.turbo, t.available == true, let limited = t.limited {
            let want = model.config.turbo.wantsTurboOff
            let pending = t.message == nil && want != nil && want != limited
            parts.append(L("터보: ") + (pending ? L("전환 중…") : (limited ? L("꺼짐") : L("켜짐"))))
        }
        if let b = d.battery { parts.append(L("배터리: ") + T(b.reason)) }
        return parts.joined(separator: " · ")
    }

    var batterySub: String? {
        let b = model.battery
        guard b.present else { return nil }
        if b.charging { return L("충전 중") }
        if b.pluggedIn { return model.config.battery.limitEnabled ? L("\(model.config.battery.limit)% 제한") : L("전원 연결") }
        return b.timeRemaining.map { Fmt.minutes($0) } ?? L("배터리 사용")
    }
}
