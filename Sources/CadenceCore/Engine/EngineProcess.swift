import Foundation
import Synchronization

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// Runs `whisper_blood session MODEL [PREPARED]` and speaks the contract in PLAN.md.
///
/// Any failure other than an error about one request ends the engine: the
/// process is killed and every waiting request fails. A half-working engine is
/// not worth repairing when a fresh one starts in a fraction of a second.
///
/// `@unchecked Sendable`: `state` is behind a lock, `unread` is touched only by
/// the reading thread, and the process and pipes are set up before anyone else sees them.
public final class EngineProcess: SpeechEngine, @unchecked Sendable {
    private struct State {
        var isReady = false
        var weights: EngineWeights?
        var ending: EngineError?
        var nextID = 1
        var waitingForReady: [CheckedContinuation<Void, any Error>] = []
        var requests: [Int: CheckedContinuation<Transcript, any Error>] = [:]
        /// Commands made while the model was still loading.
        var unsent: [String] = []
    }

    /// No real transcript line comes close to this. Without a limit, a broken
    /// engine that never ends its line would fill the memory.
    private static let longestLine = 4 << 20

    /// Only for `large-v3-turbo`. The owner allowed joining clauses for that model alone, and
    /// it is the only one whose time depends on how much sound there is.
    public let hearsClauses: Bool

    private let state = Mutex(State())
    private let clock: any DictationClock
    private let whenEnded: (@Sendable (EngineError, EngineWeights?) -> Void)?
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var unread = Data()

    var processIdentifier: Int32 { process.processIdentifier }

    public convenience init(executable: URL, model: URL, clock: any DictationClock) throws {
        try self.init(
            executable: executable, model: model, prepared: nil, clock: clock, whenEnded: nil)
    }

    /// - Parameters:
    ///   - prepared: see `PreparedWeights`. The file need not exist.
    ///   - whenEnded: called once, before any waiting request hears that the engine
    ///     has ended.
    init(
        executable: URL, model: URL, prepared: URL?, clock: any DictationClock,
        whenEnded: (@Sendable (EngineError, EngineWeights?) -> Void)?
    ) throws {
        hearsClauses = model.lastPathComponent.contains("large-v3-turbo")
        self.clock = clock
        self.whenEnded = whenEnded
        process.executableURL = executable
        process.arguments = ["session", model.path] + (prepared.map { [$0.path] } ?? [])
        process.standardInput = input
        process.standardOutput = output
        // Nobody reads the engine's log messages. Sending them nowhere means
        // they can never fill a pipe and freeze the engine.
        process.standardError = FileHandle.nullDevice

        let inputDescriptor = input.fileHandleForWriting.fileDescriptor
        Self.makeNonBlocking(inputDescriptor)
        Self.preventBrokenPipeSignal(inputDescriptor)
        do {
            try process.run()
        } catch {
            state.withLock { $0.ending = .exited }
            throw error
        }
        startReading()
    }

    deinit { end(.stopped) }

    public func stop() { end(.stopped) }

    public func waitUntilReady() async throws {
        try await withCheckedThrowingContinuation { continuation in
            let answer: Result<Void, any Error>? = state.withLock { state in
                if let ending = state.ending { return .failure(ending) }
                if state.isReady { return .success(()) }
                state.waitingForReady.append(continuation)
                return nil
            }
            if let answer { continuation.resume(with: answer) }
        }
    }

    public func transcribe(_ recording: URL, timeout: Duration) async throws -> Transcript {
        try await request("transcribe", recording, timeout: timeout)
    }

    public func draft(_ recording: URL, timeout: Duration) async throws -> Transcript {
        try await request("draft", recording, timeout: timeout)
    }

    public func abandonDraft() {
        let isSent = state.withLock { state in
            // While the model loads there is nothing to interrupt.
            guard state.ending == nil, state.isReady, !state.requests.isEmpty else { return true }
            return send("abandon\n")
        }
        if !isSent { end(.exited) }
    }

    public func keepWarm() {
        state.withLock { state in
            // A loading or working engine is busy already. A real request would have to wait,
            // and a draft would end, because any new line abandons it.
            guard state.isReady, state.ending == nil, state.requests.isEmpty else { return }
            // It only saves time, so a failure is left for a real request to find.
            _ = send("warm 1\n")
        }
    }

    private func request(
        _ verb: String, _ recording: URL, timeout: Duration
    ) async throws -> Transcript {
        // Commands are single lines, so a line break in the path would be read
        // as the start of another command.
        guard !recording.path.contains(where: \.isNewline) else {
            throw EngineError.unsupportedPath
        }
        let watchdog = Task { [clock, weak self] in
            try await clock.sleep(for: timeout)
            self?.end(.timedOut)
        }
        defer { watchdog.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            let problem: EngineError? = state.withLock { state in
                if let ending = state.ending { return ending }
                let id = state.nextID
                state.nextID += 1
                state.requests[id] = continuation
                let command = "\(verb) \(id) \(recording.path)\n"
                guard state.isReady else {
                    state.unsent.append(command)
                    return nil
                }
                if !send(command) {
                    state.requests[id] = nil
                    return .exited
                }
                return nil
            }
            if let problem {
                end(problem)
                continuation.resume(throwing: problem)
            }
        }
    }

    // MARK: - Talking to the process

    /// Never waits. Commands are tiny and rarely more than two are pending, so a
    /// full pipe means the engine has stopped reading and counts as a failure.
    private func send(_ command: String) -> Bool {
        let bytes = Array(command.utf8)
        return write(input.fileHandleForWriting.fileDescriptor, bytes, bytes.count) == bytes.count
    }

    /// Reads on a thread of its own, so the engine can always get rid of its
    /// output whatever the rest of the app is doing. The thread ends by itself
    /// when the engine is gone, because that closes the other end of the pipe.
    ///
    /// A plain thread is deliberate. Dispatch's event-driven reading crashed now
    /// and then on Linux when engines were started and stopped in quick succession.
    private func startReading() {
        let output = output.fileHandleForReading
        let thread = Thread { [weak self] in
            var chunk = [UInt8](repeating: 0, count: 65_536)
            while true {
                let count = read(output.fileDescriptor, &chunk, chunk.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { break }
                self?.receive(chunk[..<count])
            }
            // The engine closed its output, which is how a crash looks.
            self?.end(.exited)
        }
        thread.name = "Cadence engine output"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    private func receive(_ bytes: ArraySlice<UInt8>) {
        unread.append(contentsOf: bytes)
        while let lineEnd = unread.firstIndex(of: UInt8(ascii: "\n")) {
            let line = Data(unread[..<lineEnd])
            unread = Data(unread[(lineEnd + 1)...])
            guard !line.isEmpty else { continue }
            guard let message = try? EngineMessage(line: line) else { return end(.badOutput) }
            handle(message)
        }
        if unread.count > Self.longestLine { end(.badOutput) }
    }

    private func handle(_ message: EngineMessage) {
        switch message {
        case .ready(let weights):
            let (waiting, allSent) = state.withLock { state in
                state.isReady = true
                state.weights = weights
                defer { (state.waitingForReady, state.unsent) = ([], []) }
                guard state.ending == nil else { return (state.waitingForReady, true) }
                return (state.waitingForReady, state.unsent.allSatisfy(send))
            }
            waiting.forEach { $0.resume() }
            if !allSent { end(.exited) }
        case .result(let id, let transcript):
            // An id nobody is waiting for is ignored rather than guessed at.
            takeRequest(id)?.resume(returning: transcript)
        case .error(let id?, let message):
            takeRequest(id)?.resume(throwing: EngineError.reported(message))
        case .error(nil, let message):
            end(.reported(message))
        case .unknown:
            break
        }
    }

    private func takeRequest(_ id: Int) -> CheckedContinuation<Transcript, any Error>? {
        state.withLock { $0.requests.removeValue(forKey: id) }
    }

    // MARK: - Ending

    private func end(_ reason: EngineError) {
        let stopped: State? = state.withLock { state in
            guard state.ending == nil else { return nil }
            state.ending = reason
            // The engine only reads audio files, so ending it abruptly cannot
            // damage anything, and unlike a polite request it always works.
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            try? input.fileHandleForWriting.close()
            defer { (state.waitingForReady, state.requests) = ([], [:]) }
            return state
        }
        guard let stopped else { return }
        whenEnded?(reason, stopped.weights)
        stopped.waitingForReady.forEach { $0.resume(throwing: reason) }
        stopped.requests.values.forEach { $0.resume(throwing: reason) }
    }

    private static func makeNonBlocking(_ descriptor: Int32) {
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
    }

    /// By default, writing to a program that has just crashed also ends the
    /// writer. That would take Cadence down together with its engine.
    private static func preventBrokenPipeSignal(_ descriptor: Int32) {
        #if canImport(Darwin)
            _ = fcntl(descriptor, F_SETNOSIGPIPE, 1)
        #else
            signal(SIGPIPE, SIG_IGN)
        #endif
    }
}
