import Foundation

/// 명령을 실행하고 출력을 모은다. 정한 시간 안에 끝나지 않으면 종료시킨다.
enum CommandRunner {
    struct Output: Equatable, Sendable {
        var status: Int32
        var out: String
        var err: String
        var timedOut = false
        var ok: Bool { status == 0 && !timedOut }
    }

    static func run(_ path: String, _ arguments: [String], environment: [String: String] = [:],
                    timeout: TimeInterval) async -> Output {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: runBlocking(path, arguments, environment: environment, timeout: timeout))
            }
        }
    }

    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func add(_ chunk: Data) { lock.lock(); data.append(chunk); lock.unlock() }
        var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
    }

    private static func runBlocking(_ path: String, _ arguments: [String], environment: [String: String],
                                    timeout: TimeInterval) -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardInput = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }

        let readers = DispatchGroup()
        func collect(_ pipe: Pipe) -> Collector {
            let collector = Collector()
            let handle = pipe.fileHandleForReading
            readers.enter()
            DispatchQueue.global(qos: .utility).async {
                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    collector.add(chunk)
                }
                readers.leave()
            }
            return collector
        }
        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do { try process.run() } catch { return Output(status: -1, out: "", err: error.localizedDescription) }
        let out = collect(outPipe), err = collect(errPipe)

        var timedOut = false
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if finished.wait(timeout: .now() + 3) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                finished.wait()
            }
        }
        // 자식이 남긴 프로세스가 출력을 계속 붙잡고 있어도 끝없이 기다리지 않는다.
        _ = readers.wait(timeout: .now() + 2)
        return Output(status: process.terminationStatus, out: out.text, err: err.text, timedOut: timedOut)
    }
}
