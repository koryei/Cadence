import BenchCore
import Foundation

#if canImport(Glibc)
    import Glibc
#endif

/// A program that PerfBench starts and talks to, one line at a time. All
/// helpers end by themselves when their input closes, even if PerfBench crashes.
final class Helper {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var unread = Data()

    var pid: Int32 { process.processIdentifier }

    init(_ program: URL, _ arguments: [String]) throws {
        process.executableURL = program
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        // Writing to a helper that has just crashed must not end PerfBench.
        signal(SIGPIPE, SIG_IGN)
        try process.run()
    }

    deinit { stop() }

    func stop() {
        try? input.fileHandleForWriting.close()
        let deadline = Date().addingTimeInterval(2)
        while process.isRunning, Date() < deadline { usleep(5_000) }
        if process.isRunning { kill(pid, SIGKILL) }
    }

    func send(_ line: Data) throws {
        try input.fileHandleForWriting.write(contentsOf: line + Data("\n".utf8))
    }

    /// The next line, or nil if none arrives in time or the helper has ended.
    func nextLine(within seconds: Double) -> Data? {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            if let end = unread.firstIndex(of: UInt8(ascii: "\n")) {
                defer { unread = Data(unread[(end + 1)...]) }
                return Data(unread[..<end])
            }
            var waiting = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let left = deadline.timeIntervalSinceNow
            guard left > 0, poll(&waiting, 1, Int32(min(left * 1000, 60_000)) + 1) >= 0 else { return nil }
            guard waiting.revents != 0 else { continue }
            let more = output.fileHandleForReading.availableData
            guard !more.isEmpty else { return nil }
            unread += more
        }
    }
}

/// The process that hosts Cadence's code for one side.
final class Worker {
    private let helper: Helper
    var pid: Int32 { helper.pid }

    init(_ side: Side, route: PerfSettings.Route, target: Int32?) throws {
        var arguments = ["--engine", side.engine.path, "--model", side.model.path, "--insert", route.rawValue]
        // Only when needed, because workers of older versions do not know it.
        if !side.joinsClauses { arguments += ["--clauses", "off"] }
        if let target { arguments += ["--target", "\(target)"] }
        helper = try Helper(side.worker, arguments)
        _ = try reply(within: 30)
    }

    func stop() { helper.stop() }

    func run(_ command: WorkerCommand, within seconds: Double) throws -> WorkerReply {
        try helper.send(JSONEncoder().encode(command))
        return try reply(within: seconds)
    }

    private func reply(within seconds: Double) throws -> WorkerReply {
        guard let line = helper.nextLine(within: seconds) else { throw BenchError("the worker stopped answering") }
        let reply = try JSONDecoder().decode(WorkerReply.self, from: line)
        if let problem = reply.problem { throw BenchError(problem) }
        return reply
    }
}

/// The other program's text field, for the routes that need one.
final class InsertTarget {
    private let helper: Helper
    var pid: Int32 { helper.pid }

    init(_ program: URL, refusesAccessibility: Bool) throws {
        helper = try Helper(program, ["--front", "--report"] + (refusesAccessibility ? ["--refuse-accessibility"] : []))
        guard helper.nextLine(within: 10) != nil else { throw BenchError("the text field's program did not start") }
        // Coming to the front takes a moment.
        sleep(1)
    }

    func clear() throws { try helper.send(Data("clear".utf8)) }

    /// Fills in when each text became visible, which only this program knows.
    func addVisibleMoments(to traces: inout [DictationTrace]) {
        for index in traces.indices {
            guard let text = traces[index].insertedText, let started = traces[index].insertStartedAt,
                traces[index].problem == nil
            else { continue }
            while let line = helper.nextLine(within: 1) {
                guard let report = try? JSONDecoder().decode(TargetReport.self, from: line) else { continue }
                if report.visibleAt >= started, report.text.hasSuffix(text) {
                    traces[index].visibleAt = report.visibleAt
                    break
                }
            }
        }
    }
}
