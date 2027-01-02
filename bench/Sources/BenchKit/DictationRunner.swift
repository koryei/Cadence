import BenchCore
import CadenceCleanup
import CadenceCore
import CadenceFormatting
import Foundation

/// Where the benchmark lets Cadence put its text.
public protocol BenchField: Sendable {
    func clear() async
    /// Returns when the text was visible, if this field can tell.
    func insert(_ text: String) async -> (result: InsertionResult, visibleAt: Moment?)
}

/// Accepts text without showing it, so "visible" means "handed over".
public struct NoField: BenchField {
    public init() {}
    public func clear() async {}
    public func insert(_ text: String) async -> (result: InsertionResult, visibleAt: Moment?) {
        (.inserted, Clock.now)
    }
}

/// Runs clips through the same `DictationSession` as the app, with the same
/// recording, silence, draft, engine, cleanup and history code. Only the key,
/// the microphone and the text field are stand-ins.
public final class DictationRunner: Sendable {
    private let recorder = TraceRecorder()
    private let microphone = ClipMicrophone()
    private let history: HistoryStore
    private let session: DictationSession
    private let field: any BenchField
    private let clock: NumberingClock

    /// - Parameter joinsClauses: true to join finished clauses at pauses, which the app does not.
    public convenience init(
        engine: URL, model: URL, field: any BenchField, folder: URL, joinsClauses: Bool = false
    ) throws {
        // Like the app, except that nothing is prepared during a measurement: the
        // file is used if it was made beforehand.
        let weights = PreparedWeights(executable: engine, model: model, clock: SystemClock())
        weights.stop()
        try self.init(
            startEngine: { try weights.startEngine() }, field: field, folder: folder,
            joinsClauses: joinsClauses)
    }

    /// Tests use this with a pretend engine.
    init(
        startEngine: @escaping @Sendable () throws -> any SpeechEngine, field: any BenchField, folder: URL,
        joinsClauses: Bool = false
    ) throws {
        self.field = field
        history = try HistoryStore(directory: folder)
        clock = NumberingClock(recorder: recorder)
        let (recorder, microphone) = (recorder, microphone)
        var parts = DictationSession.Dependencies(
            microphone: microphone, inserter: TracedInserter(field: field, recorder: recorder), history: history,
            clock: clock,
            startEngine: startEngine,
            cleanUp: { text in
                // Cleaning and inserting belong to the dictation whose turn it is.
                let started = Clock.now
                let cleaned = TranscriptCleaner.clean(text)
                let ended = Clock.now
                recorder.note { ($0.cleanUpStartedAt, $0.cleanUpEndedAt) = (started, ended) }
                return cleaned
            })
        if joinsClauses {
            // The same rules as in the app.
            parts.clauseRules = ClauseRules(
                mayEnd: TranscriptFormatter.mayEndClause, join: TranscriptFormatter.joinClauses)
        }
        // Called once as each dictation gets its turn, which may be after the next key press.
        parts.pinEngine = {
            let dictation = recorder.beginTurn()
            return {
                TracedEngine(
                    try startEngine(), dictation: dictation, recorder: recorder, microphone: microphone)
            }
        }
        session = DictationSession(parts)
        Task { [updates = session.updates] in
            for await update in updates {
                let state = update.state
                switch state {
                case .preparing, .listening: microphone.noteListening()
                default: break
                }
                if state.isFinal { recorder.sessionFinished() }
            }
        }
    }

    public func run(_ command: WorkerCommand) async throws -> [DictationTrace] {
        // Read everything first, so that no file is loaded during a dictation.
        let clips = try command.clips.map {
            (id: $0.id, samples: try WavFile.samples(of: URL(fileURLWithPath: $0.path)))
        }
        recorder.reset()
        await field.clear()
        for clip in clips {
            await dictate(clip.id, clip.samples, pace: command.pace)
            if let gap = command.gapMs {
                try await Task.sleep(for: .milliseconds(gap), tolerance: .zero)
            } else {
                await recorder.waitUntilAllFinished()
            }
        }
        await recorder.waitUntilAllFinished()
        return try await addHistory(to: recorder.traces)
    }

    /// Returns when the key has been let go.
    private func dictate(_ clip: String, _ samples: [Int16], pace: WorkerCommand.Pace) async {
        let recorder = recorder, session = session
        let spoken = Signal()
        let index = recorder.press(clip)
        let pressed = ContinuousClock.now
        @Sendable func letGo() {
            recorder.note(index) { $0.releasedAt = Clock.now }
            session.release()
        }
        microphone.load(samples, pace: pace, whenStarted: { recorder.microphoneStarted(index) }) {
            letGo()
            spoken.fire()
        }
        session.press()
        if pace == .spoken {
            try? await Task.sleep(until: pressed + .seconds(AudioFormat.seconds(samples.count)), tolerance: .zero)
            // Cadence ignored the key, but the person has spoken and lets go.
            if !recorder.hasStarted(index) { return letGo() }
        }
        await spoken.wait()
    }

    /// Adds what the app stored about each dictation, and empties its history.
    private func addHistory(to traces: [DictationTrace]) async throws -> [DictationTrace] {
        var traces = traces
        for entry in await history.entries() {
            traces[clock.dictation(on: entry.date)].add(entry)
            try await history.delete(entry.id)
        }
        return traces
    }
}

extension DictationTrace {
    fileprivate mutating func add(_ entry: HistoryEntry) {
        func milliseconds(_ seconds: Double?) -> Double? { seconds.map { $0 * 1000 } }
        heardText = entry.originalText ?? ""
        app = AppTimings(
            finishRecording: milliseconds(entry.timings.finishRecording),
            transcribe: milliseconds(entry.timings.transcribe), save: milliseconds(entry.timings.save),
            releaseToInserted: milliseconds(entry.timings.releaseToInserted), usedDraft: entry.timings.usedDraft,
            clauses: entry.timings.clauses, soundLeft: entry.timings.soundLeft)
        if entry.outcome != .inserted { problem = entry.detail ?? entry.outcome.rawValue }
    }
}

/// Real time, but the calendar date tells which dictation an entry in the
/// history belongs to: a second after the start of the benchmark for each.
private struct NumberingClock: DictationClock {
    private let clock = SystemClock()
    private let start = Date()
    let recorder: TraceRecorder

    init(recorder: TraceRecorder) { self.recorder = recorder }

    var now: Duration { clock.now }
    var date: Date { start + Double(recorder.newest ?? 0) }
    func sleep(for duration: Duration) async throws { try await clock.sleep(for: duration) }

    func dictation(on date: Date) -> Int { Int(date.timeIntervalSince(start).rounded()) }
}

private struct TracedInserter: TextInserter {
    let field: any BenchField
    let recorder: TraceRecorder

    func insert(_ text: String) async -> InsertionResult {
        let started = Clock.now
        let (result, visibleAt) = await field.insert(text)
        let ended = Clock.now
        recorder.note {
            $0.insertStartedAt = started
            $0.insertEndedAt = ended
            $0.insertedText = text
            if result == .inserted { $0.visibleAt = visibleAt }
        }
        return result
    }
}
