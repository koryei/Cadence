import Darwin
import Foundation

/// The engine's own figures, read from its `--stats` line.
public struct EngineStats: Codable, Equatable, Sendable {
    public let loadMs, melMs, encodeMs, decodeMs, totalMs: Double

    /// Reads "load 1.2 ms, mel 3.4 ms, encode ... total 9.9 ms, 1 lanes, ...".
    public init?(statsLine: String) {
        func value(_ name: String) -> Double? {
            guard let match = statsLine.range(of: "\(name) [0-9.]+ ms", options: .regularExpression) else { return nil }
            return Double(statsLine[match].dropFirst(name.count + 1).dropLast(3))
        }
        guard let load = value("load"), let mel = value("mel"), let encode = value("encode"),
              let decode = value("decode"), let total = value("total") else { return nil }
        (loadMs, melMs, encodeMs, decodeMs, totalMs) = (load, mel, encode, decode, total)
    }
}

public struct EngineResult: Sendable {
    public let text: String
    public let stats: EngineStats
    /// From just before the process starts until it has fully exited.
    public let wallMs: Double
    /// When the transcript arrived. The rest of `wallMs` is the engine closing down.
    public let textReadyMs: Double
    /// Highest resident memory, including the model file mapped from disk.
    public let peakResidentBytes: Int
    /// Highest "memory footprint", the figure Activity Monitor shows.
    public let peakFootprintBytes: Int
}

public struct BenchError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// Starts the engine as a fresh process for one recording, as the app would.
public struct EngineRunner: Sendable {
    public let engine: URL
    public let model: URL
    private static let timeoutSeconds = 30.0

    public init(engine: URL, model: URL) {
        self.engine = engine
        self.model = model
    }

    public func transcribe(_ wav: URL) throws -> EngineResult {
        let output = Pipe(), errors = Pipe()
        let watch = Stopwatch()
        let pid = try start(arguments: ["transcribe", model.path, wav.path, "--stats"], output: output, errors: errors)

        // A hung engine is stopped and reported as a failure, not waited on for ever.
        let killer = DispatchWorkItem { kill(pid, SIGKILL) }
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.timeoutSeconds, execute: killer)

        let firstOutput = output.fileHandleForReading.availableData
        let textReadyMs = watch.totalMs()
        let text = firstOutput + output.fileHandleForReading.readDataToEndOfFile()
        let errorText = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)

        // Wait for the exit but keep the process record, so its memory peak can still be read.
        var info = siginfo_t()
        while waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT) == -1 && errno == EINTR {}
        let wallMs = watch.totalMs()
        killer.cancel()

        let footprint = peakFootprint(of: pid)
        var status: Int32 = 0
        var usage = rusage()
        while wait4(pid, &status, 0, &usage) == -1 && errno == EINTR {}

        guard status == 0 else { throw BenchError("engine ended with status \(status): \(errorText)") }
        guard let stats = EngineStats(statsLine: errorText) else { throw BenchError("no stats in: \(errorText)") }
        return EngineResult(
            text: String(decoding: text, as: UTF8.self), stats: stats, wallMs: wallMs, textReadyMs: textReadyMs,
            peakResidentBytes: Int(usage.ru_maxrss), peakFootprintBytes: footprint)
    }

    private func start(arguments: [String], output: Pipe, errors: Pipe) throws -> pid_t {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, output.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, errors.fileHandleForWriting.fileDescriptor, STDERR_FILENO)
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // Do not leak our other open files into the engine.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))

        let argv = ([engine.path] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        let code = posix_spawn(&pid, engine.path, &actions, &attributes, argv, environ)
        // Our copies must close, or reading would never reach the end.
        try output.fileHandleForWriting.close()
        try errors.fileHandleForWriting.close()
        guard code == 0 else { throw BenchError("cannot start engine: \(String(cString: strerror(code)))") }
        return pid
    }

    private func peakFootprint(of pid: pid_t) -> Int {
        var info = rusage_info_v4()
        let code = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return code == 0 ? Int(info.ri_lifetime_max_phys_footprint) : 0
    }
}
