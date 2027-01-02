import BenchCore
import CadenceCore
import Foundation
import Synchronization

/// Something that happens once and that others can wait for.
final class Signal: Sendable {
    private let stream: AsyncStream<Never>
    private let continuation: AsyncStream<Never>.Continuation

    init() { (stream, continuation) = AsyncStream.makeStream() }
    func fire() { continuation.finish() }
    func wait() async { for await _ in stream {} }
}

/// Collects the moments of each dictation. A dictation can be recorded while the one before
/// is still being processed, but the session transcribes and inserts one at a time, in
/// order. So that work belongs to the dictation whose turn it is.
final class TraceRecorder: Sendable {
    private struct State {
        var traces: [DictationTrace] = []
        /// The microphone was started for this one last.
        var newest: Int?
        var turn: Int?
        /// Recording, but not yet their turn. Oldest first.
        var waiting: [Int] = []
        /// Started but not finished, oldest first.
        var unfinished: [(index: Int, finished: Signal)] = []
    }
    private let state = Mutex(State())

    var traces: [DictationTrace] { state.withLock { $0.traces } }

    func reset() { state.withLock { $0 = State() } }

    /// Returns the number by which this key press is known from now on.
    func press(_ clip: String) -> Int {
        state.withLock { state in
            state.traces.append(DictationTrace(clip: clip))
            state.traces[state.traces.count - 1].pressedAt = Clock.now
            return state.traces.count - 1
        }
    }

    func microphoneStarted(_ index: Int) {
        let now = Clock.now
        state.withLock { state in
            state.traces[index].microphoneStartedAt = now
            state.newest = index
            state.waiting.append(index)
            state.unfinished.append((index, Signal()))
        }
    }

    func hasStarted(_ index: Int) -> Bool {
        state.withLock { $0.traces[index].microphoneStartedAt != nil }
    }

    /// The number of the dictation that was started last.
    var newest: Int? { state.withLock { $0.newest } }

    /// Call when the next dictation is about to get its engine. Returns its number.
    func beginTurn() -> Int? {
        state.withLock { state in
            if !state.waiting.isEmpty { state.turn = state.waiting.removeFirst() }
            return state.turn
        }
    }

    /// Notes something about one dictation, by default the one whose turn it is.
    func note(_ index: Int? = nil, _ change: (inout DictationTrace) -> Void) {
        state.withLock { state in
            guard let index = index ?? state.turn else { return }
            change(&state.traces[index])
        }
    }

    /// Results arrive in the order the dictations were started.
    func sessionFinished() {
        state.withLock { $0.unfinished.isEmpty ? nil : $0.unfinished.removeFirst() }?.finished.fire()
    }

    /// Returns once every started dictation has a result.
    func waitUntilAllFinished() async {
        while let next = state.withLock({ $0.unfinished.first?.finished }) { await next.wait() }
    }
}

/// Passes everything on to the real engine and notes when.
final class TracedEngine: SpeechEngine {
    private let engine: any SpeechEngine
    private let recorder: TraceRecorder
    private let microphone: ClipMicrophone
    private let dictation: Int?

    init(
        _ engine: any SpeechEngine, dictation: Int?, recorder: TraceRecorder, microphone: ClipMicrophone
    ) {
        self.engine = engine
        self.recorder = recorder
        self.microphone = microphone
        self.dictation = dictation
        let now = Clock.now
        recorder.note(dictation) {
            $0.engineLaunchedAt = $0.engineLaunchedAt ?? now
            $0.engineLaunches += 1
        }
    }

    var hearsClauses: Bool { engine.hearsClauses }

    func waitUntilReady() async throws {
        try await engine.waitUntilReady()
        let now = Clock.now
        recorder.note(dictation) { $0.engineReadyAt = $0.engineReadyAt ?? now }
    }

    func transcribe(_ recording: URL, timeout: Duration) async throws -> Transcript {
        try await timed { try await engine.transcribe(recording, timeout: timeout) }
    }

    func draft(_ recording: URL, timeout: Duration) async throws -> Transcript {
        try await timed { try await engine.draft(recording, timeout: timeout) }
    }

    func abandonDraft() { engine.abandonDraft() }
    func keepWarm() { engine.keepWarm() }

    private func timed(_ work: () async throws -> Transcript) async throws -> Transcript {
        let started = Clock.now
        var call = 0
        recorder.note(dictation) {
            call = $0.engineCalls.count
            $0.engineCalls.append(.init(startedAt: started))
        }
        microphone.noteDraft(isRunning: true)
        defer { microphone.noteDraft(isRunning: false) }
        let transcript = try await work()
        let ended = Clock.now
        recorder.note(dictation) { $0.engineCalls[call].endedAt = ended }
        return transcript
    }

    func stop() { engine.stop() }
}
