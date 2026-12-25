import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable, Identifiable {
    case overview, cpu, memory, gpu, storage, internet, battery, fans, displays, cleaner, space, duplicates, photos, uninstaller, security, updates, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: return L("개요"); case .cpu: return "CPU"; case .memory: return L("메모리"); case .gpu: return "GPU"
        case .storage: return L("저장소·네트워크"); case .internet: return L("인터넷"); case .battery: return L("배터리"); case .fans: return L("팬·온도"); case .displays: return L("디스플레이")
        case .cleaner: return L("불필요한 파일 정리"); case .space: return L("저장 공간 분석"); case .duplicates: return L("중복 파일")
        case .photos: return L("비슷한 사진"); case .uninstaller: return L("앱 제거"); case .security: return L("보안 점검"); case .updates: return L("앱 업데이트"); case .settings: return L("설정")
        }
    }
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"; case .cpu: return "cpu"; case .memory: return "memorychip"
        case .gpu: return GPUIcon.name; case .storage: return "internaldrive"; case .internet: return "network"; case .battery: return "battery.75percent"
        case .fans: return "fan"; case .displays: return "display.2"; case .cleaner: return "sparkles"; case .uninstaller: return "trash"; case .settings: return "gearshape"
        case .space: return "chart.bar.doc.horizontal"; case .duplicates: return "doc.on.doc"; case .photos: return "photo.on.rectangle"
        case .security: return "checkmark.shield"; case .updates: return "arrow.down.app"
        }
    }
}

struct DashboardView: View {
    @ObservedObject var model: AppModel
    @Binding var page: Page

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { page }, set: { if let p = $0 { page = p } })) {
                Section(L("모니터링")) { ForEach([Page.overview, .cpu, .memory, .gpu, .storage, .internet]) { link($0) } }
                Section(L("제어")) { ForEach([Page.fans, .battery, .displays]) { link($0) } }
                Section(L("정리")) { ForEach([Page.cleaner, .space, .duplicates, .photos, .uninstaller]) { link($0) } }
                Section(L("점검")) { ForEach([Page.security, .updates]) { link($0) } }
                Section { link(.settings) }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error = model.configSaveError, [.fans, .battery, .overview].contains(page) {
                        Label(error, systemImage: "lock").font(.callout).foregroundStyle(.orange)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    }
                    if [.overview, .cpu, .memory, .gpu, .storage].contains(page) { GraphRangePicker() }
                    switch page {
                    case .overview: OverviewPage(model: model)
                    case .cpu: CPUPage(model: model)
                    case .memory: MemoryPage(model: model)
                    case .gpu: GPUPage(model: model)
                    case .storage: StoragePage(model: model)
                    case .internet: InternetPage()
                    case .battery: BatteryPage(model: model)
                    case .fans: FansPage(model: model)
                    case .displays: DisplaysPage()
                    case .cleaner: CleanerPage()
                    case .space: SpacePage()
                    case .duplicates: DuplicatesPage()
                    case .photos: PhotosPage()
                    case .uninstaller: UninstallerPage()
                    case .security: SecurityPage()
                    case .updates: UpdatesPage()
                    case .settings: SettingsPage(model: model)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(page.title)
        }
        .frame(minWidth: 820, minHeight: 560)
    }

    func link(_ p: Page) -> some View { Label { Text(p.title) } icon: { iconImage(p.icon) }.tag(p) }
}

struct GraphRangePicker: View {
    @AppStorage("graph.range") private var range: GraphRange = .recent
    var body: some View {
        Picker(L("그래프 기간"), selection: $range) { ForEach(GraphRange.allCases) { Text($0.title).tag($0) } }
            .pickerStyle(.segmented).fixedSize()
    }
}

struct Card<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.background.secondary))
    }
}

// MARK: - 개요

struct OverviewPage: View {
    @ObservedObject var model: AppModel
    @AppStorage("graph.range") private var range: GraphRange = .recent
    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        LazyVGrid(columns: cols, spacing: 10) {
            Tile(icon: "cpu", title: L("CPU 사용률"), value: Fmt.pct(model.cpu.total), sub: L("사용자 \(Fmt.pct(model.cpu.user)) · 시스템 \(Fmt.pct(model.cpu.system))"),
                 history: model.cpuHistory.points(range), maxValue: 1, color: loadColor(model.cpu.total))
            Tile(icon: "memorychip", title: L("메모리"), value: Fmt.pct(model.memory.usedRatio) + " · \(Fmt.bytes(model.memory.used))",
                 sub: pressureText(model.memory.pressure), history: model.memHistory.points(range), maxValue: 1, color: .purple)
            Tile(icon: GPUIcon.name, title: "GPU", value: Fmt.pct(model.gpus.map(\.utilization).max() ?? 0), sub: model.gpus.map(\.name).joined(separator: ", "),
                 history: model.gpuHistory.points(range), maxValue: 1, color: .blue)
            Tile(icon: "thermometer.medium", title: L("CPU 온도"), value: model.cpuTemp.map { String(format: "%.1f°C", $0) } ?? "--",
                 sub: model.gpuTemp.map { String(format: "GPU %.1f°C", $0) }, history: model.tempHistory.points(range), maxValue: 105, color: .orange)
            Tile(icon: "fan", title: L("팬"), value: Metric.fanPercent(model.fans).map(Fmt.pct) ?? L("팬 없음"), sub: model.maxFanRPM.map { "\(Int($0)) RPM · \(T(model.config.mode.title))" },
                 history: model.fans.isEmpty ? [] : model.fanHistory.points(range), color: .blue)
            Tile(icon: model.battery.present ? Metric.batterySymbol(model.battery.percent, charging: model.battery.charging) : "powerplug", title: L("배터리"), value: model.battery.present ? "\(model.battery.percent)%" : L("없음"),
                 sub: model.battery.healthPercent.map { String(format: L("건강 %.0f%% · 사이클 %d"), $0, model.battery.cycleCount ?? 0) },
                 ratio: model.battery.present ? Double(model.battery.percent) / 100 : nil, color: .green)
            Tile(icon: "arrow.down.circle", title: L("다운로드"), value: Fmt.rate(model.network.down), sub: model.network.localIP, history: model.downHistory.points(range), color: .indigo)
            Tile(icon: "arrow.up.circle", title: L("업로드"), value: Fmt.rate(model.network.up), history: model.upHistory.points(range), color: .pink)
            Tile(icon: "internaldrive", title: L("저장소"), value: Fmt.pct(model.disk.usedRatio) + L(" 사용"), sub: L("\(Fmt.size(model.disk.free)) 여유 · 읽기 \(Fmt.rate(model.disk.readRate)) · 쓰기 \(Fmt.rate(model.disk.writeRate))"),
                 history: model.readHistory.points(range), color: .brown)
        }
        Card(title: L("CPU 사용 상위 프로세스")) { ProcessTable(items: Array(model.processes.sorted { $0.cpu > $1.cpu }.prefix(6)), sortByCPU: true) }
    }
}

func pressureText(_ p: Int) -> String { p >= 4 ? L("메모리 압력 위험") : p >= 2 ? L("메모리 압력 경고") : L("메모리 압력 정상") }

struct ProcessTable: View {
    var items: [ProcessUsage]
    var sortByCPU: Bool
    var body: some View {
        VStack(spacing: 4) {
            ForEach(items) { p in
                HStack {
                    Text(p.name).lineLimit(1)
                    Spacer()
                    Text(String(format: "%.1f%%", p.cpu * 100)).monospacedDigit().frame(width: 70, alignment: .trailing)
                        .foregroundStyle(sortByCPU ? .primary : .secondary)
                    Text(Fmt.bytes(p.memory)).monospacedDigit().frame(width: 90, alignment: .trailing)
                        .foregroundStyle(sortByCPU ? .secondary : .primary)
                }
                .font(.callout)
            }
            Text(L("CPU %는 코어 1개 = 100% 기준 · 현재 사용자 권한으로 볼 수 있는 프로세스")).font(.caption2).foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - CPU

struct CPUPage: View {
    @ObservedObject var model: AppModel
    @AppStorage("graph.range") private var range: GraphRange = .recent
    var body: some View {
        Card(title: L("전체 사용률 \(Fmt.pct(model.cpu.total))")) {
            Sparkline(values: model.cpuHistory.points(range), maxValue: 1, color: loadColor(model.cpu.total)).frame(height: 80)
            Row(label: L("사용자"), value: Fmt.pct(model.cpu.user))
            Row(label: L("시스템"), value: Fmt.pct(model.cpu.system))
            Row(label: L("칩"), value: Machine.chip)
            if let t = model.cpuTemp { Row(label: L("온도"), value: String(format: "%.1f°C", t)) }
        }
        if Machine.supportsTurbo { TurboCard(model: model) }
        Card(title: L("코어별 사용률 (\(model.cpu.cores.count)개)")) {
            let cols = [GridItem(.adaptive(minimum: 120), spacing: 10)]
            LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
                ForEach(Array(model.cpu.cores.enumerated()), id: \.offset) { i, v in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack { Text(L("코어 \(i + 1)")).font(.caption); Spacer(); Text(Fmt.pct(v)).font(.caption).monospacedDigit() }
                        Bar(value: v, color: loadColor(v))
                    }
                }
            }
        }
        Card(title: L("CPU 사용 상위 프로세스")) { ProcessTable(items: Array(model.processes.sorted { $0.cpu > $1.cpu }.prefix(12)), sortByCPU: true) }
    }
}

// MARK: - 메모리

struct MemoryPage: View {
    @ObservedObject var model: AppModel
    @AppStorage("graph.range") private var range: GraphRange = .recent
    var body: some View {
        let m = model.memory
        Card(title: L("사용 중 \(Fmt.bytes(m.used)) / \(Fmt.bytes(m.total))")) {
            Sparkline(values: model.memHistory.points(range), maxValue: 1, color: .purple).frame(height: 80)
            Bar(value: m.usedRatio, color: m.pressure >= 2 ? .orange : .purple)
            Row(label: L("앱 메모리"), value: Fmt.bytes(m.app))
            Row(label: L("와이어드"), value: Fmt.bytes(m.wired))
            Row(label: L("압축됨"), value: Fmt.bytes(m.compressed))
            Row(label: L("캐시된 파일"), value: Fmt.bytes(m.cached))
            Row(label: L("스왑 사용"), value: "\(Fmt.bytes(m.swapUsed)) / \(Fmt.bytes(m.swapTotal))")
            Row(label: L("메모리 압력"), value: pressureText(m.pressure))
        }
        Card(title: L("메모리 사용 상위 프로세스")) { ProcessTable(items: Array(model.processes.sorted { $0.memory > $1.memory }.prefix(12)), sortByCPU: false) }
    }
}

// MARK: - GPU

struct GPUPage: View {
    @ObservedObject var model: AppModel
    @AppStorage("graph.range") private var range: GraphRange = .recent
    var body: some View {
        Card(title: L("GPU 사용률")) {
            Sparkline(values: model.gpuHistory.points(range), maxValue: 1, color: .blue).frame(height: 80)
            ForEach(model.gpus) { g in
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Text(g.name); Spacer(); Text(Fmt.pct(g.utilization)).monospacedDigit() }
                    Bar(value: g.utilization, color: .blue)
                }
            }
            if model.gpus.isEmpty { Text(L("GPU 정보를 읽을 수 없습니다.")).foregroundStyle(.secondary) }
        }
        Card(title: L("GPU 온도")) {
            ForEach(model.sensors.filter { $0.group == .gpu }) { s in Row(label: T(s.name), value: String(format: "%.1f°C", s.value)) }
        }
    }
}

// MARK: - 디스크·네트워크

struct StoragePage: View {
    @ObservedObject var model: AppModel
    @AppStorage("graph.range") private var range: GraphRange = .recent
    var body: some View {
        let d = model.disk
        Card(title: L("저장소 \(Fmt.pct(d.usedRatio)) 사용")) {
            Bar(value: d.usedRatio, color: d.usedRatio > 0.9 ? .red : .brown)
            Row(label: L("사용"), value: "\(Fmt.size(d.total - d.free)) (\(Fmt.pct(d.usedRatio)))")
            Row(label: L("사용 가능"), value: "\(Fmt.size(d.free)) (\(Fmt.pct(1 - d.usedRatio)))")
            Row(label: L("전체"), value: Fmt.size(d.total))
            Row(label: L("읽기"), value: Fmt.rate(d.readRate))
            Sparkline(values: model.readHistory.points(range), color: .brown).frame(height: 40)
            Row(label: L("쓰기"), value: Fmt.rate(d.writeRate))
            Sparkline(values: model.writeHistory.points(range), color: .orange).frame(height: 40)
            Button(L("불필요한 파일 정리로 공간 확보…")) { DashboardWindow.shared.navigate(.cleaner) }
        }
        Card(title: L("네트워크")) {
            Row(label: L("인터페이스 / IP"), value: "\(model.network.interface ?? "-") · \(model.network.localIP ?? L("연결 안 됨"))")
            Row(label: L("다운로드"), value: Fmt.rate(model.network.down))
            Sparkline(values: model.downHistory.points(range), color: .indigo).frame(height: 40)
            Row(label: L("업로드"), value: Fmt.rate(model.network.up))
            Sparkline(values: model.upHistory.points(range), color: .pink).frame(height: 40)
        }
    }
}

// MARK: - 배터리

struct BatteryPage: View {
    @ObservedObject var model: AppModel
    var body: some View {
        let b = model.battery
        if !b.present {
            Card(title: L("배터리 없음")) { Text(L("이 Mac에는 배터리가 없습니다.")).foregroundStyle(.secondary) }
        } else {
            Card(title: L("실제 충전량 \(b.percent)%")) {
                Bar(value: Double(b.percent) / 100, color: b.percent <= 20 ? .red : .green)
                if let c = b.currentMAh, let f = b.fullMAh { Row(label: L("현재 / 완충 용량"), value: "\(c) / \(f) mAh") }
                if let sp = b.systemPercent, sp != b.percent { Row(label: L("macOS 표시값"), value: "\(sp)%") }
                Row(label: L("전원"), value: b.pluggedIn ? (b.charging ? L("충전 중") : b.fullyCharged ? L("완충") : L("연결됨 · 충전 안 함")) : L("배터리 사용"))
                if let t = b.timeRemaining { Row(label: b.charging ? L("완충까지") : L("남은 시간"), value: Fmt.minutes(t)) }
                if let w = b.watts { Row(label: L("전력"), value: String(format: "%+.1f W", w)) }
                if let a = b.adapterWatts { Row(label: L("어댑터"), value: "\(a) W") }
                if let t = b.temperature { Row(label: L("배터리 온도"), value: String(format: "%.1f°C", t)) }
                if let h = b.healthPercent { Row(label: L("최대 용량(건강도)"), value: String(format: "%.0f%%", h)) }
                if let c = b.cycleCount { Row(label: L("충전 사이클"), value: "\(c)") }
                if let c = b.condition { Row(label: L("상태"), value: c) }
            }
            Card(title: L("충전 관리")) {
                Toggle(L("과충전 방지 (충전 한도 유지)"), isOn: $model.config.battery.limitEnabled)
                HStack {
                    Text(L("충전 한도"))
                    Slider(value: Binding(get: { Double(model.config.battery.limit) },
                                          set: { model.config.battery.limit = Int($0) }), in: 50...100, step: 5)
                    Text("\(model.config.battery.limit)%").monospacedDigit().frame(width: 44)
                }
                .disabled(!model.config.battery.limitEnabled)
                if model.daemon?.battery?.method == ChargeControl.Method.bclm.rawValue {
                    Text(L("이 Mac은 한도를 하드웨어에 저장하므로 잠자기나 종료 중에도 한도가 지켜집니다. 다시 충전을 시작하는 지점은 Mac이 정하며, 실제로 멈추는 지점은 한도와 몇 % 다를 수 있습니다."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Stepper(L("재충전 시작: 한도 −\(model.config.battery.sailing)%"), value: $model.config.battery.sailing, in: 1...20)
                        .disabled(!model.config.battery.limitEnabled)
                }
                Toggle(L("최적화 충전: 배터리 40°C 이상이면 충전 일시정지"), isOn: $model.config.battery.heatProtection)
                let canDischarge = model.daemon?.battery?.canDischarge ?? true
                Toggle(L("한도보다 높으면 전원 연결 중에도 한도까지 방전"), isOn: $model.config.battery.dischargeToLimit)
                    .disabled(!model.config.battery.limitEnabled || !canDischarge)
                if !canDischarge {
                    Text(L("이 Mac은 전원 연결 중 강제 방전을 지원하지 않습니다. 한도보다 높으면 충전만 멈추고, 전원을 빼서 쓰면 한도 아래로 내려온 뒤부터 한도가 유지됩니다."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button(model.config.battery.topUp ? L("완충 진행 중… (취소)") : L("지금 한 번 100%까지 완충")) {
                        model.config.battery.topUp.toggle()
                    }
                    .disabled(!b.pluggedIn || !model.config.battery.limitEnabled)
                    Text(L("외출 전 등. 전원을 빼면 자동으로 한도 유지로 돌아갑니다.")).font(.caption).foregroundStyle(.secondary)
                }
                if let s = model.daemon?.battery, model.daemonAlive {
                    Label(T(s.reason), systemImage: s.chargingAllowed ? "bolt.fill" : "pause.circle")
                        .foregroundStyle(s.chargingAllowed ? .green : .orange)
                } else {
                    Text(L("충전 제어는 제어 데몬이 실행 중일 때만 동작합니다.")).foregroundStyle(.orange)
                }
                Text(L("macOS의 '배터리 충전 최적화'와 함께 쓰면 서로 간섭할 수 있으니 시스템 설정 > 배터리에서 끄는 것을 권장합니다. 한도를 70~80%로 두면 배터리 수명 저하를 크게 줄일 수 있습니다."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 팬·온도

struct FansPage: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Card(title: L("팬")) {
            if model.fans.isEmpty { Text(L("이 Mac에는 팬이 없습니다. 온도 모니터링만 제공합니다.")).foregroundStyle(.secondary) }
            ForEach(model.fans) { f in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(T(f.name)); Spacer()
                        Text("\(Int(f.actual)) RPM").monospacedDigit()
                        Text(f.manual ? L("수동") : L("자동")).font(.caption2).padding(.horizontal, 4)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
                    }
                    Bar(value: f.percent, color: .blue)
                    Text(L("\(Int(f.min))–\(Int(f.max)) RPM · 목표 \(Int(f.target))")).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        Card(title: L("모드")) {
            let cols = [GridItem(.adaptive(minimum: 100), spacing: 6)]
            LazyVGrid(columns: cols, spacing: 6) {
                ForEach(FanMode.allCases) { m in
                    Button { model.config.mode = m } label: { Text(T(m.title)).frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered).tint(model.config.mode == m ? .accentColor : nil)
                }
            }
            .disabled(model.fans.isEmpty)
            Text(T(model.config.mode.detail)).font(.caption).foregroundStyle(.secondary)
            if model.config.mode == .fixed {
                HStack {
                    Slider(value: $model.config.fixedPercent, in: 0...1, step: 0.05)
                    Text(Fmt.pct(model.config.fixedPercent)).monospacedDigit().frame(width: 44)
                }
            }
            if model.config.mode == .custom {
                ForEach(Array(CustomCurve.temps.enumerated()), id: \.offset) { i, t in
                    HStack {
                        Text("\(Int(t))°C").monospacedDigit().frame(width: 44, alignment: .leading)
                        Slider(value: Binding(get: { model.config.custom.percents[i] },
                                              set: { model.config.custom.set(i, $0) }), in: 0...1, step: 0.05)
                            .accessibilityLabel(L("\(Int(t))°C에서 팬 출력"))
                        Text(Fmt.pct(model.config.custom.percents[i])).monospacedDigit().frame(width: 44)
                    }
                }
                HStack {
                    Button(L("기본값으로")) { model.config.custom = CustomCurve() }.controlSize(.small)
                    Text(L("사이 온도는 이어서 계산하고, \(Int(Machine.emergencyTemp))°C에 닿으면 어떤 값이든 최대로 돌립니다.")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let d = model.daemon, model.daemonAlive {
                Text(L("적용 커브: \(T(d.effectiveCurve))") + (d.demand.map { L(" · 출력 \(Int($0 * 100))%") } ?? "")).font(.caption)
                if let m = d.message { Text(T(m)).font(.caption).foregroundStyle(.red) }
            }
            if model.config.mode == .smart, !model.runningBoostApps.isEmpty {
                Label(L("부스트: ") + model.runningBoostApps.joined(separator: ", "), systemImage: "bolt.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
            ForEach([Curve.silent, .work, .performance], id: \.name) { c in
                HStack {
                    Text(T(c.name)).frame(width: 60, alignment: .leading)
                    Text(c.points.map { "\(Int($0.t + Machine.curveOffset))°→\(Int($0.p * 100))%" }.joined(separator: "  "))
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
        }
        Card(title: L("모든 센서 (\(model.sensors.count))")) {
            ForEach(SensorGroup.allCases, id: \.self) { g in
                let items = model.sensors.filter { $0.group == g }
                if !items.isEmpty {
                    Text(T(g.title)).font(.subheadline.bold()).padding(.top, 4)
                    ForEach(items) { s in
                        HStack {
                            Text(T(s.name)).foregroundStyle(.secondary)
                            Text(s.key).foregroundStyle(.tertiary).font(.caption2.monospaced())
                            Spacer()
                            Text(String(format: "%.1f°C", s.value)).monospacedDigit().foregroundStyle(tempColor(s.value))
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }
}

// MARK: - 설정

struct SettingsPage: View {
    @ObservedObject var model: AppModel
    @AppStorage("bar.cpu") var barCPU = BarDefaults.cpu
    @AppStorage("bar.mem") var barMem = BarDefaults.mem
    @AppStorage("bar.gpu") var barGPU = BarDefaults.gpu
    @AppStorage("bar.disk") var barDisk = BarDefaults.disk
    @AppStorage("bar.temp") var barTemp = BarDefaults.temp
    @AppStorage("bar.fan") var barFan = BarDefaults.fan
    @AppStorage("bar.net") var barNet = BarDefaults.net
    @AppStorage("bar.battery") var barBattery = BarDefaults.battery

    var body: some View {
        Card(title: L("일반")) {
            Toggle(L("로그인 시 자동 실행"), isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            Text(L("팬·충전 제어 데몬은 시스템 서비스로 항상 백그라운드에서 동작합니다(앱을 꺼도 유지)."))
                .font(.caption).foregroundStyle(.secondary)
        }
        Card(title: L("메뉴바 표시 항목")) {
            Toggle(isOn: $barCPU) { Label(L("CPU 사용률 %"), systemImage: "cpu") }
            Toggle(isOn: $barMem) { Label(L("RAM 사용률 %"), systemImage: "memorychip") }
            Toggle(isOn: $barGPU) { Label { Text(L("GPU 사용률 %")) } icon: { iconImage(GPUIcon.name) } }
            Toggle(isOn: $barFan) { Label(L("팬 속도 % (최대 대비)"), systemImage: "fan") }
            Toggle(isOn: $barDisk) { Label(L("저장소 사용률 %"), systemImage: "internaldrive") }
            Toggle(isOn: $barBattery) { Label(L("배터리 %"), systemImage: "battery.75percent") }
            Toggle(isOn: $barTemp) { Label(L("CPU 온도 (°C)"), systemImage: "thermometer.medium") }
            Toggle(isOn: $barNet) { Label(L("네트워크 다운로드·업로드 속도"), systemImage: "arrow.up.arrow.down") }
        }
        UpdateCard()
        HiderCard()
        Card(title: L("부스트 앱 (스마트 모드에서 일하는 중이면 고성능 냉각)")) {
            ForEach(model.boostApps, id: \.self) { id in
                HStack {
                    Text(id).font(.callout.monospaced())
                    Spacer()
                    Button(role: .destructive) { model.boostApps.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help(L("목록에서 빼기"))
                        .accessibilityLabel(L("\(id) 목록에서 빼기"))
                }
            }
            Text(L("켜져 있기만 할 때는 조용히 두고, CPU 부하가 15%를 넘으면 고성능 커브로 바꿉니다.")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(L("앱 추가…")) { pickApp() }
                Button(L("기본값 복원")) { model.boostApps = AppModel.defaultBoostApps }
            }
        }
        UninstallCard(model: model)
        Card(title: L("개발자 후원 및 응원")) { SupportSection() }
    }

    func pickApp() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowsMultipleSelection = true
        if p.runModal() == .OK { p.urls.forEach(model.addBoostApp) }
    }
}

// MARK: - 창

@MainActor
final class DashboardWindow: NSObject, NSWindowDelegate {
    static let shared = DashboardWindow()
    private var window: NSWindow?
    private var pageState = PageState()

    final class PageState: ObservableObject { @Published var page: Page = .overview }

    struct Host: View {
        @ObservedObject var model: AppModel
        @ObservedObject var state: PageState
        var body: some View { DashboardView(model: model, page: $state.page) }
    }

    func show(model: AppModel, page: Page? = nil) {
        if let page { pageState.page = page }
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: Host(model: model, state: pageState)))
            w.title = "Corewise"
            w.setContentSize(NSSize(width: 960, height: 680))
            w.styleMask.insert(.fullSizeContentView)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        // 창이 열려 있는 동안만 Dock·Cmd+Tab에 표시
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        model.refresh()   // 창이 닫혀 있는 동안 줄여 읽던 값(프로세스·전체 센서 등)을 바로 채움
    }

    func navigate(_ p: Page) { pageState.page = p }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
