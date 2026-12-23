import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Carriers {
    static let all: [Carrier] = Bundle.main.url(forResource: "carriers", withExtension: "json")
        .flatMap { try? Carrier.load(from: $0) } ?? []
    static func find(_ id: String) -> Carrier? { all.first { $0.id == id } ?? all.first }
}

@MainActor
private enum InternetActions {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// 연결된 iPhone으로 전화를 건다. 걸기 전에 macOS가 한 번 더 확인한다.
    static func call(_ carrier: Carrier) {
        let number = (carrier.dialFromMobile ?? carrier.supportPhone).value.filter(\.isNumber)
        open("tel:\(number)")
    }

    static func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }
}

private func latencyText(_ value: Double?) -> String {
    value.map { "\(Int($0.rounded())) ms" } ?? "연결 안 됨"
}

private func kindTitle(_ kind: LinkKind) -> String { kind == .wired ? "유선" : "와이파이" }

@MainActor
private func statusColor(_ monitor: InternetMonitor) -> Color {
    guard let cause = monitor.current?.cause else { return monitor.diagnosis == .normal ? .green : .secondary }
    return cause.affectsInternet ? .red : .orange
}

// MARK: - 메뉴바 창

/// 감시를 켰을 때만 보이는 한 줄. 끊기면 원인과 신고 버튼이 함께 나온다.
struct InternetMenuSection: View {
    var model: AppModel
    @ObservedObject var monitor = InternetMonitor.shared

    var body: some View {
        if monitor.isEnabled {
            VStack(alignment: .leading, spacing: 6) {
                Button { DashboardWindow.shared.show(model: model, page: .internet) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: monitor.symbol).foregroundStyle(statusColor(monitor))
                        Text(monitor.title)
                        Spacer()
                        Text(summary).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }
                    .font(.caption)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("대시보드에서 자세히 보기")
                if let incident = monitor.current {
                    Text("원인: \(incident.cause.label)").font(.caption)
                    IncidentReportButtons(incident: incident).controlSize(.small)
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5)))
        }
    }

    private var summary: String {
        if let incident = monitor.current {
            return "\(incident.start.formatted(date: .omitted, time: .shortened))부터 "
                + ReportBuilder.durationText(incident.duration)
        }
        return (monitor.latest?.interfaces ?? [])
            .map { "\(kindTitle($0.kind)) \(latencyText($0.externalMs))" }.joined(separator: " · ")
    }
}

/// 통신사에 알릴 수 있는 장애일 때만 버튼을 보여 준다.
struct IncidentReportButtons: View {
    var incident: Incident
    @AppStorage(InternetMonitor.Key.carrier) var carrierID = "skb"
    @AppStorage(InternetMonitor.Key.planMbps) var planMbps = 500
    @AppStorage(InternetMonitor.Key.routerIsFromCarrier) var routerIsFromCarrier = false
    @State var copiedID: UUID?

    var body: some View {
        if let carrier = Carriers.find(carrierID),
           ReportBuilder.canReport(incident.cause, routerIsFromCarrier: routerIsFromCarrier) {
            HStack {
                Button(copiedID == incident.id ? "복사됨" : "신고 문구 복사") {
                    InternetActions.copy(ReportBuilder.shortText(incident, carrier: carrier,
                                                                 planMbps: planMbps, timeZone: .current))
                    copiedID = incident.id
                }
                Button("\(carrier.supportPhone.value) 전화") { InternetActions.call(carrier) }
                    .help("연결된 iPhone으로 \(carrier.name) 고객센터에 전화합니다")
            }
        }
    }
}

// MARK: - 대시보드

struct InternetPage: View {
    @ObservedObject var monitor = InternetMonitor.shared
    @AppStorage(InternetMonitor.Key.carrier) var carrierID = "skb"
    @AppStorage(InternetMonitor.Key.planMbps) var planMbps = 500
    @AppStorage(InternetMonitor.Key.routerIsFromCarrier) var routerIsFromCarrier = false
    @State var message = ""

    private var carrier: Carrier? { Carriers.find(carrierID) }
    private var plans: [Int] { (carrier?.minimumMbps.value.keys.compactMap { Int($0) } ?? [500]).sorted() }

    var body: some View {
        Card(title: "인터넷 감시") {
            Toggle("끊김을 기록하고 알림 받기",
                   isOn: Binding(get: { monitor.isEnabled }, set: { monitor.setEnabled($0) }))
            Text("10초마다 공유기와 DNS, 외부 주소 \(Sampler.targets.joined(separator: ", "))에 연결되는지 확인합니다. "
                 + "기록은 이 Mac에만 90일 동안 저장합니다. 처음 켜면 알림과 로컬 네트워크 권한을 묻습니다.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if monitor.isEnabled {
            statusCard
            carrierCard
        }
        if monitor.isEnabled || monitor.history.isEmpty == false { historyCard }
    }

    private var statusCard: some View {
        Card(title: "현재 상태") {
            Label(monitor.title, systemImage: monitor.symbol).foregroundStyle(statusColor(monitor))
            if let incident = monitor.current {
                Text("\(incident.start.formatted(date: .omitted, time: .shortened))부터 "
                     + "\(ReportBuilder.durationText(incident.duration)) · 원인: \(incident.cause.label)")
                Text(incident.cause.advice).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                IncidentReportButtons(incident: incident)
            }
            ForEach(monitor.latest?.interfaces ?? [], id: \.name) { item in
                Row(label: "\(kindTitle(item.kind)) (\(item.name))", value: latencyText(item.externalMs))
            }
            Row(label: "이번 달 끊김", value: monthText)
            if monitor.saveFailed {
                Label("기록을 저장하지 못했습니다.", systemImage: "externaldrive.badge.xmark")
                    .font(.caption).foregroundStyle(.red)
            }
            if monitor.silentGateways.isEmpty == false {
                Text("공유기가 응답하지 않아 끊긴 구간을 정확히 가리지 못할 수 있습니다. "
                     + "시스템 설정의 개인정보 보호 및 보안 > 로컬 네트워크에서 Corewise를 허용했는지 확인하세요.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("알림 설정 열기") {
                InternetActions.open("x-apple.systempreferences:com.apple.Notifications-Settings.extension")
            }
            .controlSize(.small)
        }
    }

    private var carrierCard: some View {
        Card(title: "통신사 (신고 자료에 사용)") {
            Picker("통신사", selection: $carrierID) {
                ForEach(Carriers.all) { Text($0.name).tag($0.id) }
            }
            .onChange(of: carrierID) { if plans.contains(planMbps) == false { planMbps = 500 } }
            Picker("요금제", selection: $planMbps) {
                ForEach(plans, id: \.self) { Text(planName($0)).tag($0) }
            }
            Toggle("공유기가 통신사 제공품입니다", isOn: $routerIsFromCarrier)
            if let carrier {
                Row(label: "고객센터", value: checked(carrier.supportPhone.value, carrier.supportPhone.verified))
                if let minimum = carrier.minimumMbps.value[String(planMbps)] {
                    Row(label: "최저보장속도", value: checked("\(minimum)Mbps", carrier.minimumMbps.verified))
                }
                if let page = carrier.speedTestURL {
                    Button("공식 속도 측정 페이지 열기") { NSWorkspace.shared.open(page.value) }
                } else {
                    Row(label: "공식 속도 측정 페이지", value: "확인 필요")
                }
            }
            Text("요금 감면은 통신사 공식 측정 결과로만 인정됩니다. Corewise의 기록은 참고 자료입니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var historyCard: some View {
        Card(title: "끊김 기록") {
            if monitor.history.isEmpty {
                Text("아직 기록이 없습니다.").foregroundStyle(.secondary)
            } else {
                ForEach(Array(monitor.history.suffix(50).reversed())) { incident in
                    Row(label: "\(incident.start.formatted(date: .abbreviated, time: .shortened)) · \(incident.cause.label)",
                        value: incident.isOpen ? "진행 중" : ReportBuilder.durationText(incident.duration))
                }
                HStack {
                    Button("이번 달 신고용 보고서 복사", action: copyReport)
                    Button("CSV로 저장…", action: saveCSV)
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var monthText: String {
        let total = monitor.monthTotal
        return total.count == 0 ? "없음" : "\(total.count)회 · \(ReportBuilder.durationText(total.duration))"
    }

    private func checked(_ value: String, _ verified: Bool) -> String {
        verified ? value : "\(value) (확인 필요)"
    }

    private func planName(_ mbps: Int) -> String {
        if mbps < 1000 { return "\(mbps)M" }
        return mbps % 1000 == 0 ? "\(mbps / 1000)G" : "\(Double(mbps) / 1000)G"
    }

    private func copyReport() {
        guard let carrier else { return }
        InternetActions.copy(ReportBuilder.fullText(monitor.history, carrier: carrier, planMbps: planMbps,
                                                    month: Date(), routerIsFromCarrier: routerIsFromCarrier,
                                                    timeZone: .current))
        message = "복사했습니다."
    }

    private func saveCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Corewise 인터넷 기록.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ReportBuilder.csv(monitor.history, timeZone: .current).write(to: url, atomically: true, encoding: .utf8)
            message = "저장했습니다."
        } catch {
            message = "저장하지 못했습니다."
        }
    }
}
