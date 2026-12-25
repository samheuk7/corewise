import Foundation

/// 장애가 이어지는 동안 파일에 쓰는 횟수를 줄인다. 원인이 바뀌면 바로, 아니면 1분마다 쓴다.
struct IncidentSaveThrottle {
    static let interval: TimeInterval = 60
    private var last: (id: UUID, cause: Diagnosis, end: Date)?

    mutating func shouldSave(_ incident: Incident) -> Bool {
        if let last, last.id == incident.id, last.cause == incident.cause, incident.isOpen,
           abs(incident.end.timeIntervalSince(last.end)) < Self.interval { return false }
        last = (incident.id, incident.cause, incident.end)
        return true
    }
}

final class IncidentStore {
    private let fileURL: URL
    private let newline = Data([0x0A])

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// 한 줄을 추가한다. 같은 id는 읽을 때 마지막 줄이 이긴다.
    func save(_ incident: Incident) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        var line = try encode(incident)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            try line.write(to: fileURL, options: .atomic)
            return
        }

        let handle = try FileHandle(forUpdating: fileURL)
        defer { try? handle.close() }

        // 이전 저장이 중간에 끊겼다면 새 줄에서 시작한다
        let size = try handle.seekToEnd()
        if size > 0 {
            try handle.seek(toOffset: size - 1)
            let last = try handle.read(upToCount: 1)
            let endsCleanly = last == newline
            if endsCleanly == false { line = newline + line }
        }
        _ = try handle.seekToEnd()
        try handle.write(contentsOf: line)
    }

    /// 시작 시각순. 깨진 줄은 건너뛴다.
    func load() -> [Incident] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return parse(data)
    }

    /// 오래된 기록을 지운다. 진행 중인 장애는 남긴다.
    func prune(before date: Date) throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        // 읽기에 실패하면 여기서 멈춰 기록이 지워지지 않게 한다
        let data = try Data(contentsOf: fileURL)
        let kept = parse(data).filter { $0.isOpen || $0.end >= date }
        var output = Data()
        for incident in kept { output.append(try encode(incident)) }
        try output.write(to: fileURL, options: .atomic)
    }

    /// 해당 월에 걸친 시간만 더한다.
    static func total(_ list: [Incident], inMonthOf date: Date,
                             calendar: Calendar) -> (count: Int, duration: TimeInterval) {
        guard let month = calendar.dateInterval(of: .month, for: date) else { return (0, 0) }
        var count = 0
        var duration: TimeInterval = 0
        for incident in list {
            var seconds: TimeInterval = 0
            for span in incident.spans {
                let start = max(span.start, month.start)
                let end = min(span.end, month.end)
                if end > start { seconds += end.timeIntervalSince(start) }
            }
            if seconds > 0 {
                count += 1
                duration += seconds
            }
        }
        return (count, duration)
    }

    private func encode(_ incident: Incident) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(incident) + newline
    }

    private func parse(_ data: Data) -> [Incident] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        var latest: [UUID: Incident] = [:]
        for line in data.split(separator: 0x0A) {
            guard let incident = try? decoder.decode(Incident.self, from: Data(line)) else { continue }
            latest[incident.id] = incident
        }
        return latest.values.sorted { $0.start < $1.start }
    }
}
