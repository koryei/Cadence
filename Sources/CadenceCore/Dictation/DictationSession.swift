import Foundation

/// Runs dictations, one at a time, from key press to inserted text.
///
/// ```
///             press                release, cancel or quit,
///                                  or the microphone fails
///   idle ------------> recording -------------------------> processing
///    ^                                                          |
///    +---- inserted, saved to history only, or failed ----------+
/// ```
///
/// The order of the steps is what protects the user's words. Audio is on disk
/// before anything else happens to it, text is on disk before it is inserted,
/// and audio is deleted only after its text is on disk.
///
/// A press during processing is ignored: the pill still says "Processing", and
/// running a second engine would double the memory used.
public actor DictationSession {
    public struct Dependencies: Sendable {
        public var microphone: any AudioSource
        public var inserter: any TextInserter
        public var history: HistoryStore
        public var clock: any DictationClock
        /// Starts a fresh engine without waiting for its model to load.
        public var startEngine: @Sendable () throws -> any SpeechEngine
        /// Tidies a transcript with fixed rules.
        public var cleanUp: @Sendable (String) -> String
        /// Called at each key press, after recording has started, and gives the
        /// tidying for that dictation alone. It must return at once. Without it,
        /// and for retries from history, `cleanUp` is used.
        public var beginCleanUp: (@Sendable () -> @Sendable (String) -> String)?
        /// Splits a finished transcript where the person said to start over. Nil if
        /// they did not. What is discarded stays in history, with its recording.
        public var startOver: (@Sendable (String) -> (discarded: String, kept: String)?)?
        public var draftPolicy = DraftPolicy()

        public init(
            microphone: any AudioSource, inserter: any TextInserter, history: HistoryStore,
            clock: any DictationClock = SystemClock(),
            startEngine: @escaping @Sendable () throws -> any SpeechEngine,
            cleanUp: @escaping @Sendable (String) -> String
        ) {
            self.microphone = microphone
            self.inserter = inserter
            self.history = history
            self.clock = clock
            self.startEngine = startEngine
            self.cleanUp = cleanUp
        }
    }

    public enum RetryError: Error { case recordingNotFound }

    /// Another file is still being transcribed.
    public struct FileInProgress: Error {}

    /// The one dropped file being transcribed.
    private final class FileJob {
        var engine = EngineSlot()
        var isCancelled = false
        /// A dictation started, so this attempt is given up and made again later.
        var isInterrupted = false
    }

    private enum Phase {
        case idle
        case recording(Dictation)
        case processing(Dictation)
    }

    private enum KeyEvent { case press, release, cancel, handsFree }

    /// A shorter press is almost certainly accidental, and the engine tends to
    /// invent words for such short clips.
    private static let shortestDictation = AudioFormat.sampleRate * 3 / 10

    /// On the M5, asking more often or for more work did not help.
    static let warmingPause = Duration.milliseconds(500)

    /// For one listener. A slow listener skips old states but gets the latest.
    public nonisolated let states: AsyncStream<DictationState>
    private let publisher: AsyncStream<DictationState>.Continuation
    private let keys: AsyncStream<KeyEvent>.Continuation
    private let use: Dependencies
    private var phase = Phase.idle
    private var isClosed = false
    private var retries = 0
    private var fileJob: FileJob?
    private var waitingForIdle: [CheckedContinuation<Void, Never>] = []
    /// Every running engine, including retries from history, so that quitting
    /// can stop them all.
    private var engines: [ObjectIdentifier: any SpeechEngine] = [:]

    public init(_ dependencies: Dependencies) {
        use = dependencies
        (states, publisher) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(16))
        let (events, keys) = AsyncStream.makeStream(of: KeyEvent.self)
        self.keys = keys
        // One queue keeps a quick tap in order. If press and release were
        // separate tasks, release could arrive first and leave recording on.
        Task { [weak self] in
            for await event in events { await self?.handle(event) }
        }
    }

    deinit {
        keys.finish()
        publisher.finish()
    }

    // MARK: - What the app calls

    public nonisolated func press() { keys.yield(.press) }
    public nonisolated func release() { keys.yield(.release) }
    /// Recording now goes on without the key being held.
    public nonisolated func handsFree() { keys.yield(.handsFree) }
    /// Stops without inserting. The dictation stays in history.
    public nonisolated func cancel() { keys.yield(.cancel) }

    /// Call before the app exits. Returns when the current dictation is safe on
    /// disk. It does not wait for transcription, which can be retried later.
    public func quit() async {
        isClosed = true
        switch phase {
        case .idle: break
        case .recording(let dictation):
            endRecording(dictation, early: .quit)
            await dictation.processing?.value
        case .processing(let dictation):
            abandon(dictation, .quit)
            // Once the text is stored, a slow insertion must not hold up quitting.
            if !dictation.isStored { await dictation.processing?.value }
        }
        engines.values.forEach { $0.stop() }
        engines = [:]
    }

    /// Nothing is being recorded, transcribed or inserted, also not from history.
    public var isIdle: Bool {
        if case .idle = phase { retries == 0 && fileJob == nil } else { false }
    }

    /// Returns once nothing is being recorded, transcribed or inserted for a
    /// dictation.
    public func waitForDictation() async {
        while true {
            if case .idle = phase { return }
            await withCheckedContinuation { waitingForIdle.append($0) }
        }
    }

    /// Transcribes a whole audio file, already in Cadence's own WAV format, and
    /// saves the text to history. Returns nil if it holds no words.
    ///
    /// Dictation goes first: a key press stops the file's engine at once, and
    /// the file is started over when the dictation is done. So two engines never
    /// compete for the GPU while someone is waiting for their words.
    public func transcribeFile(_ recording: URL) async throws -> HistoryEntry? {
        guard fileJob == nil else { throw FileInProgress() }
        let job = FileJob()
        fileJob = job
        defer {
            stopEngine(job.engine)
            fileJob = nil
        }
        let sampleCount = try RecordingFile.repair(recording)

        var finished: Transcript?
        while finished == nil {
            await waitForDictation()
            guard !job.isCancelled, !isClosed else { throw CancellationError() }
            job.engine = EngineSlot()
            job.isInterrupted = false
            do {
                finished = try await transcribe(
                    recording, sampleCount: sampleCount, with: job.engine)
            } catch {
                guard job.isInterrupted || job.isCancelled else { throw error }
            }
        }
        guard let transcript = finished, !transcript.isBlank else {
            guard !job.isCancelled, !isClosed else { throw CancellationError() }
            return nil
        }
        // Tidying an hour of text takes long enough to delay a key press, so it
        // is done away from the session.
        let tidy = use.cleanUp
        let original = transcript.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = await Task.detached { tidy(original) }.value
        guard !job.isCancelled, !isClosed else { throw CancellationError() }

        var entry = HistoryEntry(
            id: UUID(), date: use.clock.date, duration: AudioFormat.seconds(sampleCount),
            outcome: .saved)
        fill(&entry, with: transcript, cleanUp: { _ in cleaned })
        try await use.history.save(entry)
        return entry
    }

    /// Gives up on the file being transcribed, if there is one.
    public func cancelFile() {
        guard let job = fileJob else { return }
        job.isCancelled = true
        abandon(job.engine)
    }

    private func abandon(_ slot: EngineSlot) {
        slot.isAbandoned = true
        stopEngine(slot)
    }

    /// Transcribes a kept recording again. The text goes to history only, since
    /// the cursor has probably moved on. Dictation keeps working meanwhile.
    public func retry(_ id: UUID) async throws -> HistoryEntry {
        retries += 1
        defer { retries -= 1 }
        guard var entry = await use.history.entry(id),
            let recording = await use.history.recording(id)
        else { throw RetryError.recordingNotFound }

        let sampleCount = try RecordingFile.repair(recording)
        let engine = EngineSlot()
        defer { stopEngine(engine) }
        let transcript = try await transcribe(recording, sampleCount: sampleCount, with: engine)
        entry.detail = nil
        if transcript.isBlank || transcript.isPhantom {
            // Never replace text from an earlier attempt with nothing.
            if entry.text == nil { entry.outcome = .noWords }
        } else {
            // Everything that was said, so nothing is discarded any more.
            fill(&entry, with: transcript)
            entry.discardedText = nil
            entry.outcome = .saved
        }
        try await use.history.update(entry)
        await use.history.deleteRecordingIfTranscribed(id)
        return entry
    }

    // MARK: - Recording

    private func handle(_ event: KeyEvent) {
        switch (event, phase) {
        case (.press, .idle) where !isClosed:
            startRecording()
        case (.release, .recording(let dictation)):
            endRecording(dictation)
        case (.cancel, .recording(let dictation)):
            endRecording(dictation, early: .cancelled)
        case (.cancel, .processing(let dictation)):
            abandon(dictation, .cancelled)
        case (.handsFree, .recording(let dictation)):
            dictation.isHandsFree = true
        default:
            break
        }
    }

    private func startRecording() {
        let id = UUID()
        let pressed = use.clock.now
        let url = use.history.newRecordingURL(id)
        let file: RecordingFile
        do {
            file = try RecordingFile(creating: url)
        } catch {
            publisher.yield(.failed(.storageUnavailable))
            return
        }
        let audio: AsyncThrowingStream<[Int16], any Error>
        do {
            audio = try use.microphone.start()
        } catch {
            try? FileManager.default.removeItem(at: url)
            publisher.yield(.failed(.microphoneUnavailable))
            return
        }

        let dictation = Dictation(id: id, date: use.clock.date, pressed: pressed, file: file)
        phase = .recording(dictation)
        publisher.yield(.listening(level: 0))
        if let job = fileJob {
            job.isInterrupted = true
            abandon(job.engine)
        }
        dictation.recording = Task { await self.record(audio, into: dictation) }
        // Only now, so that a slow or broken engine cannot delay the recording.
        prepareEngine(for: dictation)
        dictation.cleanUp = use.beginCleanUp?()
    }

    private func record(
        _ audio: AsyncThrowingStream<[Int16], any Error>, into dictation: Dictation
    ) async {
        do {
            for try await samples in audio {
                try dictation.file.append(samples)
                dictation.silence.append(samples)
                guard isRecording(dictation) else { continue }
                keepEngineWarm(for: dictation)
                publisher.yield(.listening(level: dictation.silence.inputLevel))
                draftIfUseful(dictation)
            }
        } catch {
            dictation.problem = "Recording stopped early: \(error.localizedDescription)"
        }
        // The microphone or the disk gave up before the user let go. Carry on
        // with what was captured, and let the pill show that listening is over.
        if isRecording(dictation) { endRecording(dictation) }
    }

    private func isRecording(_ dictation: Dictation) -> Bool {
        if case .recording(let current) = phase { current === dictation } else { false }
    }

    private func endRecording(_ dictation: Dictation, early ending: Ending? = nil) {
        dictation.released = use.clock.now
        use.microphone.stop()
        phase = .processing(dictation)
        publisher.yield(.processing)
        if let ending { abandon(dictation, ending) }
        dictation.processing = Task { await self.process(dictation) }
    }

    /// The user cancelled or quit, so the engine's answer is no longer needed.
    private func abandon(_ dictation: Dictation, _ ending: Ending) {
        guard dictation.ending == nil else { return }
        dictation.ending = ending
        dictation.engine.isAbandoned = true
        stopEngine(dictation.engine)
    }

    /// The graphics processor slows down while it waits for the person to finish
    /// speaking. A tiny job now and then keeps it quick for the real work.
    ///
    /// Paced by the audio that arrives, so there is no timer, and it ends with
    /// the recording. Hands-free recordings can last minutes, so they get none.
    private func keepEngineWarm(for dictation: Dictation) {
        guard !dictation.isHandsFree, let engine = dictation.engine.current else { return }
        let now = use.clock.now
        if let last = dictation.lastWarmed, now - last < Self.warmingPause { return }
        dictation.lastWarmed = now
        engine.keepWarm()
    }

    // MARK: - Drafts

    private func draftIfUseful(_ dictation: Dictation) {
        guard !dictation.draftsDisabled, let engine = dictation.engine.current,
            use.draftPolicy.shouldDraft(
                dictation.silence, draftedSamples: dictation.draft?.sampleCount ?? 0,
                draftInFlight: dictation.draftInFlight)
        else { return }

        let url = use.history.draftURL(dictation.id)
        guard let sampleCount = try? dictation.file.writeSnapshot(to: url) else {
            dictation.draftsDisabled = true
            return
        }
        dictation.draftInFlight = true
        dictation.draft = Draft(
            sampleCount: sampleCount,
            transcript: Task {
                let result = try? await engine.transcribe(
                    url, timeout: Self.timeout(sampleCount: sampleCount))
                dictation.draftInFlight = false
                try? FileManager.default.removeItem(at: url)
                if result == nil {
                    // Drafts only save time. After one failure, stop asking for
                    // them, but have a healthy engine waiting for the release.
                    dictation.draftsDisabled = true
                    self.replaceEngine(engine, for: dictation)
                }
                return result
            })
    }

    // MARK: - Processing

    private func process(_ dictation: Dictation) async {
        // Wait for the last captured audio to reach the file.
        await dictation.recording?.value
        let result = await finish(dictation)
        stopEngine(dictation.engine)
        phase = .idle
        publisher.yield(result)
        waitingForIdle.forEach { $0.resume() }
        waitingForIdle = []
        await use.history.removeExpiredDaily()
    }

    private func finish(_ dictation: Dictation) async -> DictationState {
        let isOnlySilence = dictation.silence.isOnlySilence(since: 0)
        let isShort = dictation.file.sampleCount < Self.shortestDictation
        if isOnlySilence, isShort || dictation.silence.isInaudible {
            try? FileManager.default.removeItem(at: dictation.file.url)
            return .failed(dictation.problem == nil ? .noSpeech : .microphoneUnavailable)
        }
        do {
            try dictation.file.finish()
        } catch {
            return await keepRecording(dictation, .notTranscribed, detail: "\(error)")
        }
        dictation.timings.finishRecording = secondsSince(dictation.released)

        if isOnlySilence {
            // Probably an empty room, but it may be a very quiet voice. The engine
            // tends to invent words for a room, so nothing is inserted. The person
            // can still have the recording transcribed from History.
            let kept = await keepRecording(dictation, .noWords)
            let isMicrophoneBroken = dictation.problem != nil
            return isMicrophoneBroken && kept == .savedToHistoryOnly(.noWords)
                ? .failed(.microphoneUnavailable) : kept
        }
        if dictation.ending == nil, isShort {
            return await keepRecording(dictation, .tooShort)
        }
        let transcribing = use.clock.now
        let transcript: Transcript
        do {
            transcript = try await finalTranscript(of: dictation)
        } catch {
            return await keepRecording(dictation, .notTranscribed, detail: "\(error)")
        }
        // Free the model's memory now instead of after the insertion.
        stopEngine(dictation.engine)
        dictation.timings.transcribe = secondsSince(transcribing)
        if transcript.isBlank || transcript.isPhantom {
            return await keepRecording(dictation, .noWords)
        }
        return await deliver(transcript, of: dictation)
    }

    /// The draft if it certainly contains every word, else the whole recording.
    private func finalTranscript(of dictation: Dictation) async throws -> Transcript {
        if let draft = dictation.draft, dictation.silence.isOnlySilence(since: draft.sampleCount),
            let transcript = await draft.transcript.value,
            use.draftPolicy.canUse(
                transcript, coveringSamples: draft.sampleCount, of: dictation.silence)
        {
            dictation.timings.usedDraft = true
            return transcript
        }
        return try await transcribe(
            dictation.file.url, sampleCount: dictation.file.sampleCount, with: dictation.engine)
    }

    /// Saves the text and only then inserts it.
    private func deliver(_ transcript: Transcript, of dictation: Dictation) async -> DictationState {
        var entry = dictation.entry(.saved)
        let cleaning = use.clock.now
        let split = dictation.ending == nil ? use.startOver?(transcript.text) : nil
        fill(&entry, with: transcript, keeping: split?.kept, cleanUp: dictation.cleanUp)
        entry.discardedText = split?.discarded
        // "Never mind, scratch that": everything was taken back.
        let isAllDiscarded = split?.kept.isBlank == true
        entry.timings.cleanUp = secondsSince(cleaning)

        let saving = use.clock.now
        do {
            try await use.history.save(entry)
            dictation.isStored = true
        } catch {
            // Carry on: the cursor is now the best place left for these words.
            // The recording stays on disk and is recovered at the next launch.
        }
        entry.timings.save = secondsSince(saving)

        let result: DictationState
        if dictation.ending != nil || isAllDiscarded {
            if dictation.ending == .cancelled || isAllDiscarded { entry.outcome = .cancelled }
            result = .savedToHistoryOnly(.cancelled)
        } else {
            let inserting = use.clock.now
            switch await use.inserter.insert(entry.text ?? transcript.text) {
            case .inserted:
                entry.outcome = .inserted
                result = .inserted
            case .notInserted(let reason):
                entry.detail = "The text could not be inserted: \(reason.rawValue)."
                result = .savedToHistoryOnly(.insertionFailed(reason))
            }
            entry.timings.insert = secondsSince(inserting)
            entry.timings.releaseToInserted = secondsSince(dictation.released)
        }

        guard dictation.isStored else {
            return result == .inserted ? .inserted : .failed(.storageUnavailable)
        }
        // If this fails, the entry still holds the text and says "saved".
        try? await use.history.update(entry)
        await use.history.deleteRecordingIfTranscribed(entry.id)
        return result
    }

    /// Ends a dictation that has no text. The recording stays available.
    private func keepRecording(
        _ dictation: Dictation, _ outcome: HistoryEntry.Outcome, detail: String? = nil
    ) async -> DictationState {
        var entry = dictation.entry(outcome)
        entry.detail = dictation.problem ?? detail
        switch dictation.ending {
        case .cancelled:
            entry.outcome = .cancelled
            entry.detail = nil
        case .quit:
            entry.outcome = .notTranscribed
            entry.detail = "Cadence was closed before this recording was transcribed."
        case nil: break
        }
        do {
            try await use.history.save(entry)
        } catch {
            return .failed(.storageUnavailable)
        }
        return switch entry.outcome {
        case .cancelled: .savedToHistoryOnly(.cancelled)
        case .tooShort: .savedToHistoryOnly(.tooShort)
        case .noWords: .savedToHistoryOnly(.noWords)
        case .notTranscribed, .saved, .inserted: .failed(.notTranscribed)
        }
    }

    private func fill(
        _ entry: inout HistoryEntry, with transcript: Transcript, keeping kept: String? = nil,
        cleanUp: (@Sendable (String) -> String)? = nil
    ) {
        let original = transcript.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // If nothing is left, the entry shows all of it, like a cancelled one.
        let wanted = kept.flatMap { $0.isBlank ? nil : $0 } ?? original
        let cleaned = (cleanUp ?? use.cleanUp)(wanted)
        entry.originalText = original
        // Tidying must never make a whole dictation disappear.
        entry.text = cleaned.isBlank ? wanted : cleaned
        entry.mayBeIncomplete = transcript.hitLimit
    }

    // MARK: - Engines

    /// Starts an engine while the user is still speaking. A failure here is not
    /// reported, because `transcribe` starts another engine if there is none.
    private func prepareEngine(for dictation: Dictation) {
        guard let engine = try? launchEngine(in: dictation.engine) else { return }
        Task {
            do {
                try await engine.waitUntilReady()
                dictation.timings.engineReady = secondsSince(dictation.pressed)
            } catch {
                replaceEngine(engine, for: dictation)
            }
        }
    }

    /// Replaces an engine that failed during recording, at most once.
    private func replaceEngine(_ failed: any SpeechEngine, for dictation: Dictation) {
        guard isRecording(dictation), dictation.engine.current === failed else { return }
        stopEngine(dictation.engine)
        guard !dictation.engineReplaced else { return }
        dictation.engineReplaced = true
        prepareEngine(for: dictation)
    }

    /// Transcribes a whole recording. If the engine fails, tries once more with
    /// a fresh one.
    private func transcribe(
        _ recording: URL, sampleCount: Int, with slot: EngineSlot
    ) async throws -> Transcript {
        var failure: any Error = EngineError.stopped
        for _ in 1...2 where !slot.isAbandoned && !isClosed {
            do {
                let engine = try slot.current ?? launchEngine(in: slot)
                return try await engine.transcribe(
                    recording, timeout: Self.timeout(sampleCount: sampleCount))
            } catch {
                failure = error
                stopEngine(slot)
            }
        }
        throw failure
    }

    private func launchEngine(in slot: EngineSlot) throws -> any SpeechEngine {
        let engine = try use.startEngine()
        slot.current = engine
        engines[ObjectIdentifier(engine)] = engine
        return engine
    }

    private func stopEngine(_ slot: EngineSlot) {
        guard let engine = slot.current else { return }
        engine.stop()
        engines[ObjectIdentifier(engine)] = nil
        slot.current = nil
    }

    /// Generous, because it only has to catch an engine that is stuck. Published
    /// speeds are far quicker, even with loading the model included.
    private static func timeout(sampleCount: Int) -> Duration {
        .seconds(10 + AudioFormat.seconds(sampleCount) / 4)
    }

    private func secondsSince(_ start: Duration) -> Double {
        (use.clock.now - start) / .seconds(1)
    }
}

// MARK: - One dictation

private enum Ending { case cancelled, quit }

/// The engine currently working for one dictation or retry.
private final class EngineSlot {
    var current: (any SpeechEngine)?
    var isAbandoned = false
}

/// A transcript of the recording from its very beginning up to a pause.
private struct Draft {
    let sampleCount: Int
    /// Gives nil if the draft failed.
    let transcript: Task<Transcript?, Never>
}

/// Everything about the dictation in progress. Used only inside the session.
private final class Dictation {
    let id: UUID
    let date: Date
    let pressed: Duration
    let file: RecordingFile
    let engine = EngineSlot()
    var released = Duration.zero
    var silence = SilenceTracker()
    var recording: Task<Void, Never>?
    var processing: Task<Void, Never>?
    /// Tidies this dictation only, using what was on screen at the key press.
    var cleanUp: (@Sendable (String) -> String)?
    var draft: Draft?
    var draftInFlight = false
    var draftsDisabled = false
    var engineReplaced = false
    var isHandsFree = false
    var lastWarmed: Duration?
    var ending: Ending?
    /// Why recording stopped before the user let go.
    var problem: String?
    /// The text is safely in history.
    var isStored = false
    var timings = StageTimings()

    init(id: UUID, date: Date, pressed: Duration, file: RecordingFile) {
        self.id = id
        self.date = date
        self.pressed = pressed
        self.file = file
    }

    func entry(_ outcome: HistoryEntry.Outcome) -> HistoryEntry {
        var entry = HistoryEntry(
            id: id, date: date, duration: AudioFormat.seconds(file.sampleCount), outcome: outcome)
        entry.timings = timings
        entry.detail = problem
        return entry
    }
}
