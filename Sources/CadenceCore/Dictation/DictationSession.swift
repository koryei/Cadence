import Foundation
import Synchronization

/// Runs dictations from key press to inserted text.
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
/// In Live Stream Mode, phrases are transcribed and typed one by one while
/// recording goes on; processing then only finishes the last ones. The recording of
/// the whole session still stays on disk until every word of it is stored as text.
///
/// Somebody may press the key again while the text before is still being prepared. Their
/// words must not be lost, so recording starts at once. Everything else waits its turn:
/// the next dictation gets its engine only when the one before it is over. So there are
/// never two engines for dictation in memory, and texts arrive in the order they were said.
public actor DictationSession {
    public struct Dependencies: Sendable {
        public var microphone: any AudioSource
        public var inserter: any TextInserter
        public var history: HistoryStore
        public var clock: any DictationClock
        /// Starts a fresh engine without waiting for its model to load.
        public var startEngine: @Sendable () throws -> any SpeechEngine
        /// Called once for each dictation, retry or file, and gives what then starts all
        /// of its engines. So a change of mode never reaches a dictation under way.
        public var pinEngine: (@Sendable () -> @Sendable () throws -> any SpeechEngine)?
        /// Tidies a transcript with fixed rules.
        public var cleanUp: @Sendable (String) -> String
        /// Called at each key press, after recording has started, and gives the
        /// tidying for that dictation alone. It must return at once. Without it,
        /// and for retries from history, `cleanUp` is used.
        public var beginCleanUp: (@Sendable () -> CleanUp)?
        /// Splits a finished transcript where the person said to start over. Nil if
        /// they did not. What is discarded stays in history, with its recording.
        public var startOver: (@Sendable (String) -> (discarded: String, kept: String)?)?
        /// Allows clauses to be transcribed one by one while the key is held, and joined.
        /// Without it, everything is always transcribed in one piece.
        public var clauseRules: ClauseRules?
        public var draftPolicy = DraftPolicy()
        public var phrasePolicy = PhrasePolicy()

        /// Tidies a transcript. In Live Stream Mode it also gets everything written
        /// before this phrase, which may be empty, and returns exactly what to type
        /// after it, including the space in between. Otherwise that is nil.
        public typealias CleanUp = @Sendable (_ transcript: String, _ before: String?) -> String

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

    public enum RetryError: Error { case recordingNotFound, stillRecording }

    /// Another file is still being transcribed.
    public struct FileInProgress: Error {}

    /// The one dropped file being transcribed.
    private final class FileJob {
        var engine = EngineSlot()
        var isCancelled = false
        /// A dictation started, so this attempt is given up and made again later.
        var isInterrupted = false
    }

    private enum KeyEvent { case press(Int), live(Int32?), release, cancel }

    /// A shorter press is almost certainly accidental, and the engine tends to
    /// invent words for such short clips.
    private static let shortestDictation = AudioFormat.sampleRate * 3 / 10

    /// On the M5, asking more often or for more work did not help.
    static let warmingPause = Duration.milliseconds(500)

    /// With less real sound than this, the microphone was not ready in time. No word is
    /// this short, and the engine would only make one up.
    private static let leastLiveSound = AudioFormat.sampleRate * 15 / 100

    /// Kept in front of a clause, so that it does not begin in the middle of a sound.
    private static let silenceBeforeClause = AudioFormat.sampleRate * 3 / 10

    /// For one listener. A slow listener skips old updates but gets the latest.
    public nonisolated let updates: AsyncStream<DictationUpdate>
    private let publisher: AsyncStream<DictationUpdate>.Continuation
    private let keys: AsyncStream<KeyEvent>.Continuation
    private let pressCount = Mutex(0)
    private let use: Dependencies
    /// The dictation whose key is held.
    private var recorded: Dictation?
    /// Released but not finished, oldest first. Only the first one is being worked on.
    private var released: [Dictation] = []
    private var isClosed = false
    private var retries = 0
    private var fileJob: FileJob?
    private var waitingForIdle: [CheckedContinuation<Void, Never>] = []
    /// Every running engine, including retries from history, so that quitting
    /// can stop them all.
    private var engines: [ObjectIdentifier: any SpeechEngine] = [:]

    public init(_ dependencies: Dependencies) {
        use = dependencies
        (updates, publisher) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(16))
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

    /// Starts a dictation, also while earlier ones are still being processed.
    ///
    /// - Returns: the number that `updates` uses for this dictation.
    @discardableResult
    public nonisolated func press() -> Int {
        pressCount.withLock { count in
            count += 1
            keys.yield(.press(count))
            return count
        }
    }
    /// Switches the current recording to Live Stream Mode. Nothing said so far is lost.
    ///
    /// - Parameter app: the process number of the app that was in front at the first
    ///   press. If unknown, the words only go to history.
    public nonisolated func goLive(in app: Int32?) { keys.yield(.live(app)) }
    public nonisolated func release() { keys.yield(.release) }
    /// Stops the recording without inserting it. If nothing is being recorded, no text
    /// that is still being prepared is inserted either. Everything stays in history.
    public nonisolated func cancel() { keys.yield(.cancel) }

    /// Call before the app exits. Returns when every dictation is safe on
    /// disk. It does not wait for transcription, which can be retried later.
    public func quit() async {
        isClosed = true
        if let recorded { endRecording(recorded, early: .quit) }
        released.forEach { abandon($0, .quit) }
        // Once the text is stored, a slow insertion must not hold up quitting.
        for dictation in released where !dictation.isStored { await dictation.processing?.value }
        engines.values.forEach { $0.stop() }
        engines = [:]
    }

    /// Nothing is being recorded, transcribed or inserted, also not from history.
    public var isIdle: Bool {
        !isDictating && retries == 0 && fileJob == nil
    }

    private var isDictating: Bool { recorded != nil || !released.isEmpty }

    /// Returns once nothing is being recorded, transcribed or inserted for a
    /// dictation.
    public func waitForDictation() async {
        while isDictating {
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
        guard let transcript = finished, !transcript.isBlank, !transcript.isInvented else {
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
        fill(&entry, with: transcript, cleanUp: { _, _ in cleaned })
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
        // Its recording is still growing, or about to be transcribed anyway.
        guard recorded?.id != id, !released.contains(where: { $0.id == id }) else {
            throw RetryError.stillRecording
        }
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
        switch event {
        case .press(let number):
            if recorded == nil, !isClosed { startRecording(number) }
        case .live(let app):
            if let recorded {
                // Even if the switch fails, no key is held from here on.
                recorded.isHandsFree = true
                startLiveStream(recorded, in: app)
            }
        case .release:
            if let recorded { endRecording(recorded) }
        case .cancel:
            if let recorded {
                endRecording(recorded, early: .cancelled)
            } else {
                released.forEach { abandon($0, .cancelled) }
            }
        }
    }

    private func startRecording(_ number: Int) {
        let id = UUID()
        let pressed = use.clock.now
        let url = use.history.newRecordingURL(id)
        let file: RecordingFile
        do {
            file = try RecordingFile(creating: url)
        } catch {
            publish(.failed(.storageUnavailable), number)
            return
        }
        // Before the microphone, which can take a moment to start.
        publish(.preparing, number)
        let audio: AsyncThrowingStream<[Int16], any Error>
        do {
            audio = try use.microphone.start()
        } catch {
            try? FileManager.default.removeItem(at: url)
            publish(.failed(.microphoneUnavailable), number)
            return
        }

        let dictation = Dictation(
            id: id, number: number, date: use.clock.date, pressed: pressed, file: file)
        recorded = dictation
        if let job = fileJob {
            job.isInterrupted = true
            abandon(job.engine)
        }
        dictation.recording = Task { await self.record(audio, into: dictation) }
        // Only now, so that a slow or broken engine cannot delay the recording.
        if let earlier = released.last {
            dictation.turn = Task {
                await earlier.processing?.value
                self.beginTurn(of: dictation)
            }
        } else {
            beginTurn(of: dictation)
        }
    }

    /// Nothing else is being transcribed or inserted from here on, and what is on the
    /// screen includes the text of the dictation before.
    private func beginTurn(of dictation: Dictation) {
        guard !dictation.engine.isAbandoned, !isClosed else { return }
        prepareEngine(for: dictation)
        dictation.cleanUp = use.beginCleanUp?()
    }

    private func publish(_ state: DictationState, _ number: Int) {
        publisher.yield(DictationUpdate(dictation: number, state: state))
    }

    private func record(
        _ audio: AsyncThrowingStream<[Int16], any Error>, into dictation: Dictation
    ) async {
        do {
            for try await samples in audio {
                try dictation.file.append(samples)
                dictation.silence.append(samples)
                dictation.live?.hear(samples, &dictation.silence)
                guard isRecording(dictation) else { continue }
                // Once there was sound, the person knows that they can speak.
                publish(
                    dictation.silence.liveSampleCount > 0
                        ? .listening(level: dictation.silence.inputLevel) : .preparing,
                    dictation.number)
                if let live = dictation.live {
                    if live.isOver(dictation.silence) { endRecording(dictation) }
                } else {
                    draftIfUseful(dictation)
                    keepEngineWarm(for: dictation)
                }
            }
        } catch {
            dictation.problem = "Recording stopped early: \(error.localizedDescription)"
        }
        // The microphone or the disk gave up before the user let go. Carry on
        // with what was captured, and let the pill show that listening is over.
        if isRecording(dictation) { endRecording(dictation) }
    }

    var isLive: Bool { recorded?.live != nil }

    private func isRecording(_ dictation: Dictation) -> Bool { recorded === dictation }

    private func endRecording(_ dictation: Dictation, early ending: Ending? = nil) {
        dictation.released = use.clock.now
        use.microphone.stop()
        recorded = nil
        released.append(dictation)
        publish(.processing, dictation.number)
        if let ending { abandon(dictation, ending) }
        dictation.processing = Task {
            await dictation.turn?.value
            await self.process(dictation)
        }
    }

    /// The user cancelled or quit, so the engine's answer is no longer needed.
    private func abandon(_ dictation: Dictation, _ ending: Ending) {
        guard dictation.ending == nil else { return }
        dictation.ending = ending
        dictation.engine.isAbandoned = true
        dictation.live?.permit.revoke()
        stopEngine(dictation.engine)
    }

    /// The graphics processor slows down while it waits for the person to finish speaking. A
    /// tiny job now and then keeps it quick for the real work.
    ///
    /// Paced by the audio that arrives, so there is no timer, and it ends with the key. Live
    /// Stream Mode can last minutes, so it gets none.
    private func keepEngineWarm(for dictation: Dictation) {
        guard !dictation.isHandsFree, dictation.draft == nil, let engine = dictation.engine.current
        else { return }
        let now = use.clock.now
        if let last = dictation.lastWarmed, now - last < Self.warmingPause { return }
        dictation.lastWarmed = now
        engine.keepWarm()
    }

    // MARK: - Drafts

    /// Transcribes the sound since the last cut, if the person has paused.
    private func draftIfUseful(_ dictation: Dictation) {
        abandonUselessDraft(dictation)
        guard !dictation.draftsDisabled, wasReady(dictation), let engine = dictation.engine.current,
            use.draftPolicy.shouldDraft(
                dictation.silence,
                draftedSamples: max(dictation.clauses.end, dictation.abandonedUpTo),
                draftInFlight: dictation.draft != nil)
        else { return }

        let silence = dictation.silence
        let rules = engine.hearsClauses ? use.clauseRules : nil
        let start = dictation.clauses.beginNext(
            speechSamples: silence.speechSampleCount, isLast: false, policy: use.draftPolicy,
            rules: rules)
        let end = dictation.file.sampleCount
        guard end - start <= use.draftPolicy.longestPiece else { return }
        guard let clip = try? writeClip(from: start, of: dictation) else {
            dictation.draftsDisabled = true
            return
        }
        dictation.draftEnd = end
        dictation.draft = Task {
            let transcript = try? await engine.draft(
                clip.url, timeout: Self.timeout(sampleCount: clip.sampleCount)
            ).checked(against: clip.url)
            dictation.draft = nil
            dictation.draftEnd = nil
            try? FileManager.default.removeItem(at: clip.url)
            if dictation.abandonedUpTo == end {
                // Also if the answer was quicker. The engine is healthy, and the whole
                // recording is transcribed at the next pause or at the end.
            } else if let transcript {
                dictation.clauses.add(
                    .init(
                        start: start, end: end, speechAtEnd: silence.speechSampleCount,
                        endsInPause: silence.endsInRealPause, transcript: transcript),
                    rules: rules)
            } else {
                // Drafts only save time. After one failure, stop asking for them and
                // transcribe everything at the end, with a healthy engine waiting for it.
                dictation.draftsDisabled = true
                dictation.clauses = Clauses()
                self.replaceEngine(engine, for: dictation)
            }
        }
    }

    /// Something that may be a word came after the sound of the draft, so its text can never be
    /// used (see `DraftPolicy.canUse`). The engine does one thing at a time. Without this, the
    /// transcription that counts would wait until the useless one is finished.
    private func abandonUselessDraft(_ dictation: Dictation) {
        guard let end = dictation.draftEnd, !dictation.silence.isOnlySilence(since: end),
            // With clauses, a draft is of use even if more words follow it.
            use.clauseRules == nil || dictation.engine.current?.hearsClauses != true
        else { return }
        abandonDraft(dictation)
    }

    private func abandonDraft(_ dictation: Dictation) {
        guard let end = dictation.draftEnd, end > dictation.abandonedUpTo else { return }
        dictation.abandonedUpTo = end
        dictation.engine.current?.abandonDraft()
    }

    /// Puts the sound from `start` until now in a file of its own, for the engine.
    private func writeClip(
        from start: Int, of dictation: Dictation
    ) throws -> (url: URL, sampleCount: Int) {
        var first = start
        if start > 0 {
            // After a long pause, nearly all of it can go. Only certain silence is left
            // out, and the engine still hears a moment of it before the first word.
            let silence = dictation.silence.certainSilence(from: start)
            first += max(0, silence - Self.silenceBeforeClause)
        }
        // Only one such clip exists at a time.
        let url = use.history.draftURL(dictation.id)
        try dictation.file.writeClip(first..<dictation.file.sampleCount, to: url)
        return (url, dictation.file.sampleCount - first)
    }

    // MARK: - Processing

    private func process(_ dictation: Dictation) async {
        // Wait for the last captured audio to reach the file.
        await dictation.recording?.value
        let result =
            if let live = dictation.live {
                await finish(live, of: dictation)
            } else {
                await finish(dictation)
            }
        stopEngine(dictation.engine)
        released.removeAll { $0 === dictation }
        publish(result, dictation.number)
        waitingForIdle.forEach { $0.resume() }
        waitingForIdle = []
        // Housekeeping must not delay a dictation that is waiting for its turn.
        if !isDictating { await use.history.removeExpiredDaily() }
    }

    private func wasReady(_ dictation: Dictation) -> Bool {
        dictation.silence.liveSampleCount >= Self.leastLiveSound
    }

    /// Ends a dictation whose microphone was not ready in time. The engine is not asked.
    private func finishNotReady(_ dictation: Dictation) async -> DictationState {
        let reason: FailureReason =
            dictation.problem == nil ? .microphoneNotReady : .microphoneUnavailable
        if dictation.silence.isOnlySilence(since: 0) {
            try? FileManager.default.removeItem(at: dictation.file.url)
            return .failed(reason)
        }
        // Too little for a word, but it is a sound the person made, so it stays.
        try? dictation.file.finish()
        let kept = await keepRecording(dictation, .tooShort)
        return kept == .savedToHistoryOnly(.tooShort) ? .failed(reason) : kept
    }

    private func finish(_ dictation: Dictation) async -> DictationState {
        guard wasReady(dictation) else { return await finishNotReady(dictation) }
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

    /// What was transcribed while the key was held plus the rest, or else the whole
    /// recording in one piece. That is slower and never wrong, so any doubt leads to it.
    private func finalTranscript(of dictation: Dictation) async throws -> Transcript {
        abandonUselessDraft(dictation)
        // The engine does one thing at a time, so this wait costs nothing.
        await dictation.draft?.value
        if let transcript = await clauseTranscript(of: dictation) { return transcript }
        dictation.timings.soundLeft = AudioFormat.seconds(dictation.file.sampleCount)
        return try await transcribe(
            dictation.file.url, sampleCount: dictation.file.sampleCount, with: dictation.engine)
    }

    private func clauseTranscript(of dictation: Dictation) async -> Transcript? {
        let (silence, policy) = (dictation.silence, use.draftPolicy)
        let rules = use.clauseRules
        if let latest = dictation.clauses.latest, silence.isOnlySilence(since: latest.end) {
            let isAlone = dictation.clauses.finished.isEmpty
            guard policy.canUse(latest.transcript, coveringSamples: latest.end, of: silence),
                isAlone || policy.isPlausible(latest),
                let transcript = dictation.clauses.joined(rules)
            else { return nil }
            dictation.timings.usedDraft = true
            dictation.timings.clauses = dictation.clauses.finished.count + 1
            return transcript
        }

        guard let engine = dictation.engine.current, engine.hearsClauses, rules != nil else {
            return nil
        }
        let start = dictation.clauses.beginNext(
            speechSamples: silence.speechSampleCount, isLast: true, policy: policy, rules: rules)
        guard start > 0, let clip = try? writeClip(from: start, of: dictation) else { return nil }
        defer { try? FileManager.default.removeItem(at: clip.url) }
        guard
            let transcript = try? await transcribe(
                clip.url, sampleCount: clip.sampleCount, with: dictation.engine)
        else { return nil }
        let last = Clauses.Clause(
            start: start, end: dictation.file.sampleCount, speechAtEnd: silence.speechSampleCount,
            endsInPause: true, transcript: transcript)
        dictation.clauses.add(last, rules: rules)
        // Without `latest`, the cut before it was taken back.
        guard policy.isPlausible(last), dictation.clauses.latest != nil,
            let joined = dictation.clauses.joined(rules)
        else { return nil }
        dictation.timings.clauses = dictation.clauses.finished.count + 1
        dictation.timings.soundLeft = AudioFormat.seconds(clip.sampleCount)
        return joined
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
        cleanUp: Dependencies.CleanUp? = nil
    ) {
        let original = transcript.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // If nothing is left, the entry shows all of it, like a cancelled one.
        let wanted = kept.flatMap { $0.isBlank ? nil : $0 } ?? original
        let cleaned = cleanUp?(wanted, nil) ?? use.cleanUp(wanted)
        entry.originalText = original
        // Tidying must never make a whole dictation disappear.
        entry.text = cleaned.isBlank ? wanted : cleaned
        entry.mayBeIncomplete = transcript.hitLimit
    }

    // MARK: - Live Stream Mode

    private func startLiveStream(_ dictation: Dictation, in app: Int32?) {
        guard dictation.live == nil,
            // Without it, this stays an ordinary dictation, typed at the end.
            let audio = try? dictation.file.samples()
        else { return }
        let (id, history) = (dictation.id, use.history)
        let live = LiveStream(audio: audio, app: app, policy: use.phrasePolicy) {
            history.phraseURL(id, number: $0)
        }
        dictation.live = live
        // Phrases are transcribed on their own, and the first would end the draft anyway.
        abandonDraft(dictation)
        live.typing = Task { await self.typePhrases(of: live, in: dictation) }
    }

    /// Works through the phrases one at a time, so they arrive in order.
    private func typePhrases(of live: LiveStream, in dictation: Dictation) async {
        // Not before the text of the previous dictation.
        await dictation.turn?.value
        for await phrase in live.phrases {
            defer { try? FileManager.default.removeItem(at: phrase.url) }
            // After a gap, the whole recording has to be transcribed again anyway.
            guard live.gap == nil else { continue }
            let transcript: Transcript
            do {
                transcript = try await transcribe(
                    phrase.url, sampleCount: phrase.sampleCount, with: dictation.engine)
            } catch {
                live.noteGap("\(error)")
                continue
            }
            guard live.hasWords(transcript, in: phrase) else { continue }

            let original = transcript.text.trimmingCharacters(in: .whitespacesAndNewlines)
            live.add(
                original: original, text: tidy(original, after: live.text, in: dictation),
                hitLimit: transcript.hitLimit)
            // The text is on disk before it is typed. Until the session is over the
            // entry counts as incomplete, which also keeps the recording.
            var entry = liveEntry(live, of: dictation)
            entry.mayBeIncomplete = true
            try? await use.history.save(entry)
            await type(live, of: dictation)
        }
        if let lostEnd = live.lostEnd { live.noteGap(lostEnd) }
        // The person may be back in the right app by now.
        if live.notTyped != nil { await type(live, of: dictation) }
    }

    private func tidy(_ phrase: String, after before: String, in dictation: Dictation) -> String {
        if let cleanUp = dictation.cleanUp { return cleanUp(phrase, before) }
        let text = use.cleanUp(phrase)
        return before.isEmpty || text.isBlank ? text : " " + text
    }

    private func type(_ live: LiveStream, of dictation: Dictation) async {
        guard live.hasTextToType, dictation.ending == nil else { return }
        guard let app = live.app else { return live.noteTyping(.notSent(.noTextField)) }
        live.noteTyping(
            await use.inserter.insertPhrase(live.waiting, into: app, permit: live.permit))
    }

    private func liveEntry(_ live: LiveStream, of dictation: Dictation) -> HistoryEntry {
        var entry = dictation.entry(.saved)
        entry.originalText = live.original
        entry.text = live.text.isBlank ? live.original : live.text
        return entry
    }

    /// Types what is left and decides how the session went.
    private func finish(_ live: LiveStream, of dictation: Dictation) async -> DictationState {
        // Makes the recording a complete file. If that fails, a retry repairs it.
        try? dictation.file.finish()
        let isSilent = dictation.silence.isOnlySilence(since: 0)
        live.finish(dictation.silence, wasReady: wasReady(dictation))
        await live.typing?.value
        stopEngine(dictation.engine)
        guard wasReady(dictation) else { return await finishNotReady(dictation) }

        if isSilent {
            try? FileManager.default.removeItem(at: dictation.file.url)
            return .failed(dictation.problem == nil ? .noSpeech : .microphoneUnavailable)
        }
        guard !live.original.isEmpty else {
            return await keepRecording(
                dictation, live.gap == nil ? .noWords : .notTranscribed, detail: live.gap)
        }

        var entry = liveEntry(live, of: dictation)
        entry.mayBeIncomplete =
            live.gap != nil || live.mayMissWords || live.leftOutInvented || dictation.problem != nil
        entry.timings.releaseToInserted = secondsSince(dictation.released)
        let result: DictationState
        if dictation.ending == .cancelled {
            entry.outcome = .cancelled
            result = .savedToHistoryOnly(.cancelled)
        } else if let gap = live.gap {
            entry.detail =
                dictation.ending == .quit
                ? "Cadence was closed before the last words were transcribed."
                : dictation.problem ?? gap
            result = .failed(.notTranscribed)
        } else if let reason = live.notTyped {
            entry.detail = "The end of the text could not be inserted: \(reason.rawValue)."
            result = .savedToHistoryOnly(.insertionFailed(reason))
        } else if dictation.problem != nil {
            // Everything heard was typed, but the person may have spoken on.
            result = .failed(.microphoneUnavailable)
        } else if live.text.isBlank {
            result = .savedToHistoryOnly(.noWords)
        } else if live.waiting.isEmpty {
            entry.outcome = .inserted
            result = .inserted
        } else {
            // Quitting: the text is complete, but the end of it was not typed.
            result = .savedToHistoryOnly(.cancelled)
        }
        do {
            try await use.history.save(entry)
            dictation.isStored = true
        } catch {
            return result == .inserted ? .inserted : .failed(.storageUnavailable)
        }
        await use.history.deleteRecordingIfTranscribed(entry.id)
        return result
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
                    recording, timeout: Self.timeout(sampleCount: sampleCount)
                ).checked(against: recording)
            } catch {
                failure = error
                stopEngine(slot)
            }
        }
        throw failure
    }

    private func launchEngine(in slot: EngineSlot) throws -> any SpeechEngine {
        let start = slot.start ?? use.pinEngine?() ?? use.startEngine
        slot.start = start
        let engine = try start()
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
    var start: (@Sendable () throws -> any SpeechEngine)?
    var current: (any SpeechEngine)?
    var isAbandoned = false
}

/// Everything about the dictation in progress. Used only inside the session.
private final class Dictation {
    let id: UUID
    /// The number of its key press.
    let number: Int
    let date: Date
    let pressed: Duration
    let file: RecordingFile
    let engine = EngineSlot()
    var released = Duration.zero
    var silence = SilenceTracker()
    var recording: Task<Void, Never>?
    /// Ends when the dictation before this one is over. Nil if there was none.
    var turn: Task<Void, Never>?
    var processing: Task<Void, Never>?
    /// Tidies this dictation only, using what was on screen at the key press.
    var cleanUp: DictationSession.Dependencies.CleanUp?
    var clauses = Clauses()
    /// Transcribes the sound since the last cut. Nil when none is being made.
    var draft: Task<Void, Never>?
    /// The draft being made covers the recording up to here. Nil when none is being made.
    var draftEnd: Int?
    /// Up to where the last abandoned draft reached. Only new speech is worth another one.
    var abandonedUpTo = 0
    /// Set once the person has tapped twice.
    var live: LiveStream?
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

    init(id: UUID, number: Int, date: Date, pressed: Duration, file: RecordingFile) {
        self.id = id
        self.number = number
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
