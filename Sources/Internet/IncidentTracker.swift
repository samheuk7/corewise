import Foundation

struct DateSpan: Codable, Equatable {
    var start: Date
    var end: Date

    init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
}

struct Incident: Codable, Equatable, Identifiable {
    let id: UUID
    var cause: Diagnosis
    var spans: [DateSpan]
    var isOpen: Bool

    init(id: UUID = UUID(), cause: Diagnosis, spans: [DateSpan], isOpen: Bool) {
        self.id = id
        self.cause = cause
        self.spans = spans
        self.isOpen = isOpen
    }

    var start: Date { spans.first?.start ?? .distantPast }
    var end: Date { spans.last?.end ?? start }
    var duration: TimeInterval {
        spans.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }
}

enum IncidentEvent: Equatable {
    case started(Incident)
    case updated(Incident)
    case recovered(Incident)
}

struct IncidentTracker {
    private let interval: TimeInterval
    private var current: Incident?
    private var lastDate: Date?
    private var pendingStart: Date?
    private var pendingCount = 0
    private var firstSuccess: Date?
    private var needsNewSpan = false
    // 최근에 나온 판정일수록 뒤에 둔다
    private var causes: [(diagnosis: Diagnosis, count: Int)] = []

    init(interval: TimeInterval = 10) {
        self.interval = interval
    }

    mutating func ingest(_ diagnosis: Diagnosis, at date: Date) -> IncidentEvent? {
        if let last = lastDate, date.timeIntervalSince(last) > interval * 3 {
            // 잠자기 등으로 관측이 끊김
            clearPending()
            firstSuccess = nil
            needsNewSpan = current != nil
        }
        lastDate = date
        return diagnosis == .normal ? success(at: date) : failure(diagnosis, at: date)
    }

    private mutating func success(at date: Date) -> IncidentEvent? {
        guard var incident = current else {
            clearPending()
            return nil
        }
        guard let recoveredAt = firstSuccess else {
            firstSuccess = date
            return nil
        }
        if needsNewSpan == false {
            incident.spans[incident.spans.count - 1].end = recoveredAt
        }
        incident.isOpen = false
        current = nil
        firstSuccess = nil
        needsNewSpan = false
        clearPending()
        return .recovered(incident)
    }

    private mutating func failure(_ diagnosis: Diagnosis, at date: Date) -> IncidentEvent? {
        firstSuccess = nil
        count(diagnosis)

        if var incident = current {
            if needsNewSpan {
                incident.spans.append(DateSpan(start: date, end: date))
                needsNewSpan = false
            } else {
                incident.spans[incident.spans.count - 1].end = date
            }
            incident.cause = mainCause(fallback: diagnosis)
            current = incident
            return .updated(incident)
        }

        let start = pendingStart ?? date
        pendingStart = start
        pendingCount += 1
        guard pendingCount >= 3 else { return nil }

        let incident = Incident(cause: mainCause(fallback: diagnosis),
                                spans: [DateSpan(start: start, end: date)],
                                isOpen: true)
        current = incident
        return .started(incident)
    }

    private mutating func clearPending() {
        pendingStart = nil
        pendingCount = 0
        if current == nil { causes = [] }
    }

    private mutating func count(_ diagnosis: Diagnosis) {
        var total = 1
        if let index = causes.firstIndex(where: { $0.diagnosis == diagnosis }) {
            total += causes[index].count
            causes.remove(at: index)
        }
        causes.append((diagnosis: diagnosis, count: total))
    }

    private func mainCause(fallback: Diagnosis) -> Diagnosis {
        var best = (diagnosis: fallback, count: 0)
        for item in causes where item.count >= best.count { best = item }
        return best.diagnosis
    }
}
