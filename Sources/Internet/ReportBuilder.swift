import Foundation

extension Diagnosis {
    var label: String {
        switch self {
        case .normal: return "정상"
        case .offline: return "네트워크에 연결되지 않음"
        case .noAddress: return "IP를 받지 못함"
        case .interfaceOnly(.wired): return "유선만 끊김"
        case .interfaceOnly(.wifi): return "와이파이만 끊김"
        case .router: return "공유기"
        case .beyondRouter: return "공유기 바깥(모뎀·회선)"
        case .dns: return "DNS"
        case .indeterminate: return "구간을 특정할 수 없음"
        }
    }
}

enum ReportBuilder {
    private static let disclaimer =
        "사용자 Mac에서 측정한 참고 자료이며, 통신사 공식 측정 결과가 아닙니다."

    static func canReport(_ cause: Diagnosis, routerIsFromCarrier: Bool) -> Bool {
        switch cause {
        case .beyondRouter: return true
        case .router, .indeterminate: return routerIsFromCarrier
        default: return false
        }
    }

    static func shortText(_ incident: Incident, carrier: Carrier,
                                 planMbps: Int, timeZone: TimeZone) -> String {
        let format = "yyyy-MM-dd HH:mm"
        let start = text(incident.start, format, timeZone)
        let end = incident.isOpen ? "진행 중" : text(incident.end, format, timeZone)
        return [
            "인터넷 끊김으로 점검을 요청합니다. (\(carrier.name) \(planLabel(planMbps)))",
            "발생 \(start) / 복구 \(end) / 지속 \(durationText(incident.duration))",
            finding(incident.cause),
            disclaimer,
        ].joined(separator: "\n")
    }

    /// 통신사에 알릴 수 있는 장애만 합산한다.
    static func fullText(_ list: [Incident], carrier: Carrier, planMbps: Int,
                                month: Date, routerIsFromCarrier: Bool,
                                timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let selected = list.filter {
            canReport($0.cause, routerIsFromCarrier: routerIsFromCarrier)
                && IncidentStore.total([$0], inMonthOf: month, calendar: calendar).count > 0
        }
        let total = IncidentStore.total(selected, inMonthOf: month, calendar: calendar)

        var lines = [
            "인터넷 장애 기록 (\(text(month, "yyyy년 M월", timeZone)))",
            "통신사: \(carrier.name) \(planLabel(planMbps))",
            "장애 \(total.count)회 · 합계 \(durationText(total.duration))",
            "",
        ]
        let format = "yyyy-MM-dd HH:mm"
        for (index, incident) in selected.enumerated() {
            let start = text(incident.start, format, timeZone)
            let end = incident.isOpen ? "진행 중" : text(incident.end, format, timeZone)
            lines.append("\(index + 1). \(start) ~ \(end) "
                + "(\(durationText(incident.duration))) \(incident.cause.label)")
        }
        lines += ["", disclaimer]
        return lines.joined(separator: "\n")
    }

    /// Excel에서 한글이 깨지지 않도록 BOM으로 시작한다.
    static func csv(_ list: [Incident], timeZone: TimeZone) -> String {
        let format = "yyyy-MM-dd HH:mm:ss"
        let rows = list.map { incident -> String in
            let end = incident.isOpen ? "" : text(incident.end, format, timeZone)
            return [text(incident.start, format, timeZone), end,
                    String(Int(incident.duration)), incident.cause.label].joined(separator: ",")
        }
        let header = "\u{FEFF}시작,복구,지속(초),원인"
        return ([header] + rows).joined(separator: "\r\n")
    }

    private static func finding(_ cause: Diagnosis) -> String {
        switch cause {
        case .beyondRouter:
            return "공유기까지는 정상이었고, 그 바깥(모뎀 또는 회선)에서 연결되지 않았습니다."
        case .router:
            return "공유기가 응답하지 않았습니다. 공유기는 통신사 제공품입니다."
        case .indeterminate:
            return "외부에 연결되지 않았으나 구간은 특정하지 못했습니다."
        default:
            return "확인된 상태: \(cause.label)"
        }
    }

    private static func planLabel(_ mbps: Int) -> String {
        if mbps < 1000 { return "\(mbps)M" }
        let giga = Double(mbps) / 1000
        return giga == giga.rounded() ? "\(Int(giga))G" : "\(giga)G"
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        if minutes < 1 { return "1분 미만" }
        if minutes < 60 { return "\(minutes)분" }
        return minutes % 60 == 0 ? "\(minutes / 60)시간" : "\(minutes / 60)시간 \(minutes % 60)분"
    }

    private static func text(_ date: Date, _ format: String, _ timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}
