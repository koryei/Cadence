import Foundation
import Synchronization
import Testing

@testable import CadenceCore

/// A session with stand-ins around it, and real files on disk.
final class Rig: Sendable {
    let folder: TemporaryFolder
    let clock = ManualClock()
    let microphone: FakeMicrophone
    let inserter: FakeInserter
    let history: HistoryStore
    let session: DictationSession
    let started = Locked<[FakeEngine]>([])
    private let requests: AsyncStream<FakeEngine.Request>

    init(
        microphone: FakeMicrophone = FakeMicrophone(), inserter: FakeInserter = FakeInserter(),
        folder: TemporaryFolder? = nil,
        startEngine: (@Sendable () throws -> any SpeechEngine)? = nil,
        beginCleanUp: (@Sendable () -> DictationSession.Dependencies.CleanUp)? = nil,
        startOver: (@Sendable (String) -> (discarded: String, kept: String)?)? = nil,
        pinEngine: (@Sendable () -> @Sendable () throws -> any SpeechEngine)? = nil,
        clauseRules: ClauseRules? = nil, draftPolicy: DraftPolicy = DraftPolicy(),
        cleanUp: @escaping @Sendable (String) -> String = { $0 }
    ) throws {
        self.folder = try folder ?? TemporaryFolder()
        self.microphone = microphone
        self.inserter = inserter
        history = try HistoryStore(directory: self.folder.url, clock: clock)
        let (requests, sender) = AsyncStream.makeStream(of: FakeEngine.Request.self)
        self.requests = requests
        var parts = DictationSession.Dependencies(
            microphone: microphone, inserter: inserter, history: history, clock: clock,
            startEngine: startEngine ?? { [started] in
                let engine = FakeEngine(requests: sender)
                started.value.withLock { $0.append(engine) }
                return engine
            },
            cleanUp: cleanUp)
        parts.beginCleanUp = beginCleanUp
        parts.startOver = startOver
        parts.clauseRules = clauseRules
        parts.pinEngine = pinEngine
        parts.draftPolicy = draftPolicy
        session = DictationSession(parts)
    }

    /// Presses the key and waits until the microphone is on.
    func press() async {
        session.press()
        await state { $0 == .preparing }
        while !microphone.isOn { await Task.yield() }
    }

    /// Presses twice, as far as the session can tell.
    func goLive(in app: Int32? = 7) async {
        await press()
        session.goLive(in: app)
        await session.waitUntilLive()
    }

    func nextRequest() async -> FakeEngine.Request {
        for await request in requests { return request }
        fatalError("The session went away")
    }

    /// Answers every request until cancelled, as a real engine does. For sounds in which
    /// Cadence may or may not find a pause to draft in before it notices the release.
    func answerAll(with text: String) -> Task<Void, Never> {
        Task { [requests] in
            for await request in requests { request.reply(text) }
        }
    }

    @discardableResult
    func result() async -> DictationState { await state(\.isFinal) }

    @discardableResult
    func state(_ matches: (DictationState) -> Bool) async -> DictationState {
        for await update in session.updates where matches(update.state) { return update.state }
        fatalError("The session went away")
    }

    var wasEngineAsked: Bool { started.value.withLock { $0.contains(where: \.wasAsked) } }
    var inserted: [String] { inserter.inserted.withLock { $0 } }
    var warmed: Int { started.value.withLock { $0 }.reduce(0) { $0 + $1.warmed.withLock { $0 } } }

    /// One piece of sound. Returns once the session is done with it.
    func hearPiece(_ samples: [Int16] = speech(0.1)) async {
        microphone.hear(samples)
        await state { if case .listening = $0 { true } else { false } }
        // The session does the rest without a break, so it is over when this is answered.
        _ = await session.isLive
    }
}

extension DictationSession {
    func waitUntilLive() async { while !isLive { await Task.yield() } }
}

/// A lock that can be captured by a closure.
final class Locked<Value: Sendable>: Sendable {
    let value: Mutex<Value>
    init(_ value: Value) { self.value = Mutex(value) }
}

@Suite(.timeLimit(.minutes(1)))
struct DictationSessionTests {
    private func onlyEntry(_ store: HistoryStore) async throws -> HistoryEntry {
        let entries = await store.entries()
        try #require(entries.count == 1)
        return entries[0]
    }

    // MARK: - The normal path and drafts

    @Test func wholeRecordingIsTidiedStoredAndInserted() async throws {
        let rig = try Rig(cleanUp: { $0.replacingOccurrences(of: "um ", with: "") })
        // The last syllable is still in the microphone when the key goes up.
        rig.microphone.tail.withLock { $0 = speech(0.1) }
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        let request = await rig.nextRequest()
        #expect(request.sampleCount == 17_600)
        rig.clock.advance(by: .milliseconds(200))
        request.reply(" um hello")

        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["hello"])
        let entry = try await onlyEntry(rig.history)
        #expect(entry.outcome == .inserted)
        #expect(entry.originalText == "um hello")
        #expect(entry.timings.releaseToInserted == 0.2)
        #expect(rig.folder.files("wav").isEmpty)
        #expect(request.engine.isStopped)
    }

    /// What was on screen at one key press must not affect another dictation.
    @Test func eachDictationHasItsOwnTidying() async throws {
        let presses = Locked(0)
        let rig = try Rig(beginCleanUp: {
            let number = presses.value.withLock { $0 += 1; return $0 }
            return { text, _ in "\(text) \(number)" }
        })
        for _ in 1...2 {
            await rig.press()
            rig.microphone.hear(speech(1))
            rig.session.release()
            await rig.nextRequest().reply("hello")
            #expect(await rig.result() == .inserted)
        }
        #expect(rig.inserted == ["hello 1", "hello 2"])
    }

    /// Words cleared by voice might have been cleared by mistake.
    @Test func clearedWordsAndTheirRecordingStayInHistory() async throws {
        let rig = try Rig(startOver: { text in
            text.hasPrefix("one") ? (discarded: "one. Start over.", kept: "two") : nil
        })
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().reply("one. Start over. two")
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["two"])

        let entry = try await onlyEntry(rig.history)
        #expect(entry.discardedText == "one. Start over.")
        #expect(entry.originalText == "one. Start over. two")
        #expect(rig.folder.files("wav").count == 1)

        // Transcribing it again from history brings everything back.
        async let retried = rig.session.retry(entry.id)
        await rig.nextRequest().reply("one. Start over. two")
        #expect(try await retried.text == "one. Start over. two")
        #expect(try await retried.discardedText == nil)
        #expect(rig.folder.files("wav").isEmpty)
    }

    @Test func clearingEverythingInsertsNothingAndLosesNothing() async throws {
        let rig = try Rig(startOver: { (discarded: $0, kept: "") })
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().reply("one. Scratch that.")
        #expect(await rig.result() == .savedToHistoryOnly(.cancelled))
        #expect(rig.inserted.isEmpty)
        let entry = try await onlyEntry(rig.history)
        #expect(entry.outcome == .cancelled)
        #expect(entry.text == "one. Scratch that.")
        #expect(rig.folder.files("wav").count == 1)
    }

    @Test func draftIsUsedWhenOnlySilenceFollows() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1) + room(0.5))
        let draft = await rig.nextRequest()
        rig.microphone.hear(room(0.5))
        rig.session.release()
        // Still in flight at release: it is waited for, not repeated.
        await rig.state { $0 == .processing }
        draft.reply("hello")
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["hello"])
        #expect(try await onlyEntry(rig.history).timings.usedDraft)
        #expect(rig.folder.files("draft").isEmpty)
    }

    /// The case PLAN.md worries about most, whether the draft is finished or
    /// still running when the person speaks again.
    @Test(arguments: [true, false], [quietWord(), speech(0.3)])
    func wordsAfterADraftAreNeverLost(draftFinishesFirst: Bool, lastWord: [Int16]) async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1) + room(0.5))
        let draft = await rig.nextRequest()
        if draftFinishesFirst { draft.reply("send it") }
        rig.microphone.hear(lastWord + room(0.1))
        rig.session.release()
        if !draftFinishesFirst { draft.reply("send it") }

        let whole = await rig.nextRequest()
        #expect(whole.sampleCount == 24_000 + 4_800 + 1_600)
        whole.reply("send it please")
        await rig.result()
        #expect(rig.inserted == ["send it please"])
    }

    /// The engine must be free as soon as the draft is useless, and it is not a failure.
    @Test(arguments: [true, false])
    func aDraftThatCannotBeUsedIsAbandoned(speaksBeforeRelease: Bool) async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1) + room(0.5))
        let draft = await rig.nextRequest()
        #expect(draft.engine.abandonedDrafts.withLock { $0 } == 0)
        if speaksBeforeRelease {
            rig.microphone.hear(speech(0.5))
        } else {
            rig.microphone.tail.withLock { $0 = speech(0.5) }
            rig.session.release()
        }
        while draft.engine.abandonedDrafts.withLock({ $0 }) == 0 { await Task.yield() }
        draft.fail(.reported("the draft was abandoned"))
        if speaksBeforeRelease {
            // The next pause gets a draft of everything, from the same engine.
            // A real microphone goes on, but here the sound could be over too soon.
            while !rig.folder.files("draft").isEmpty { await Task.yield() }
            rig.microphone.hear(room(0.5))
            let second = await rig.nextRequest()
            #expect(second.engine === draft.engine && second.sampleCount > 32_000)
            rig.session.release()
            second.reply("send it please")
        } else {
            let whole = await rig.nextRequest()
            #expect(whole.engine === draft.engine && whole.sampleCount == 32_000)
            whole.reply("send it please")
        }
        await rig.result()
        #expect(rig.inserted == ["send it please"])
        #expect(draft.engine.abandonedDrafts.withLock { $0 } == 1)
    }

    // MARK: - Keeping the engine warm

    @Test func theEngineIsKeptWarmOnlyWhileTheKeyIsHeld() async throws {
        let rig = try Rig()
        await rig.press()
        await rig.hearPiece()
        await rig.hearPiece()
        #expect(rig.warmed == 1)
        rig.clock.advance(by: DictationSession.warmingPause)
        await rig.hearPiece()
        #expect(rig.warmed == 2)

        // What is still in the microphone at the release is no reason for more.
        rig.microphone.tail.withLock { $0 = speech(0.1) }
        rig.clock.advance(by: .seconds(1))
        rig.session.release()
        await rig.nextRequest().reply("hello")
        #expect(await rig.result() == .inserted)
        rig.clock.advance(by: .seconds(60))
        #expect(rig.warmed == 2)
    }

    @Test func aRunningDraftIsNotDisturbedByWarming() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1) + room(0.5))
        let draft = await rig.nextRequest()
        let before = rig.warmed
        rig.clock.advance(by: .seconds(1))
        await rig.hearPiece(room(0.1))
        #expect(rig.warmed == before)
        draft.reply("hello")
        rig.session.release()
        #expect(await rig.result() == .inserted)
    }

    @Test func thereIsNoWarmingInLiveStreamMode() async throws {
        let rig = try Rig()
        await rig.press()
        await rig.hearPiece()
        rig.session.goLive(in: 7)
        await rig.session.waitUntilLive()
        rig.clock.advance(by: .seconds(1))
        await rig.hearPiece()
        #expect(rig.warmed == 1)
    }

    // MARK: - Failures

    @Test func engineDeathIsRetriedWithAFreshEngine() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        let first = await rig.nextRequest()
        first.fail(.exited)
        let second = await rig.nextRequest()
        #expect(second.engine !== first.engine)
        #expect(first.engine.isStopped)
        second.reply("hello")
        #expect(await rig.result() == .inserted)
    }

    /// The mode is read once. A retry after the person has switched keeps the first one.
    @Test func aDictationKeepsItsEngineChoiceWhenTheEngineIsReplaced() async throws {
        let (requests, sender) = AsyncStream.makeStream(of: FakeEngine.Request.self)
        let chosen = Locked("default")
        let started = Locked<[String]>([])
        let rig = try Rig(pinEngine: {
            let pinned = chosen.value.withLock { $0 }
            return {
                started.value.withLock { $0.append(pinned) }
                return FakeEngine(requests: sender)
            }
        })
        var next = requests.makeAsyncIterator()
        await rig.press()
        rig.microphone.hear(speech(1))
        chosen.value.withLock { $0 = "ultra fast" }
        rig.session.release()
        await next.next()?.fail(.exited)
        await next.next()?.reply("hello")
        #expect(await rig.result() == .inserted)
        #expect(started.value.withLock { $0 } == ["default", "default"])

        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await next.next()?.reply("again")
        await rig.result()
        #expect(started.value.withLock { $0.last } == "ultra fast")
    }

    @Test func failedDraftDoesNotAffectTheResult() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1) + room(0.5))
        await rig.nextRequest().fail(.exited)
        rig.session.release()
        let whole = await rig.nextRequest()
        #expect(whole.sampleCount == 24_000)
        whole.reply("hello")
        await rig.result()
        #expect(rig.inserted == ["hello"])
    }

    @Test func recordingSurvivesTwoEngineFailuresAndCanBeRetried() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().fail(.exited)
        await rig.nextRequest().fail(.timedOut)
        #expect(await rig.result() == .failed(.notTranscribed))
        let entry = try await onlyEntry(rig.history)
        #expect(entry.outcome == .notTranscribed)

        let retried = Task { try await rig.session.retry(entry.id) }
        let request = await rig.nextRequest()
        // An update must not restart Cadence now.
        #expect(await !rig.session.isIdle)
        #expect(request.sampleCount == 16_000)
        request.reply("hello")
        #expect(try await retried.value.text == "hello")
        #expect(await rig.session.isIdle)
        #expect(try await onlyEntry(rig.history).outcome == .saved)
        #expect(rig.inserted.isEmpty)
        #expect(rig.folder.files("wav").isEmpty)
        #expect(request.engine.isStopped)
    }

    /// A retry that hears nothing must not invent text either, and the recording
    /// has to stay so the next attempt can still use it.
    @Test(arguments: [0.95, 0])
    func aRetryThatHearsNothingAddsNoWordsAndKeepsTheRecording(noSpeech: Double) async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().fail(.exited)
        // The engine is replaced after a death, so a second failure is what ends the
        // attempt; one alone leaves the session waiting for the new engine.
        await rig.nextRequest().fail(.timedOut)
        #expect(await rig.result() == .failed(.notTranscribed))
        let entry = try await onlyEntry(rig.history)

        let retried = Task { try await rig.session.retry(entry.id) }
        await rig.nextRequest().reply("Thank you.", noSpeech: noSpeech)
        #expect(try await retried.value.outcome == .noWords)
        #expect(try await retried.value.text == nil)
        #expect(rig.folder.files("wav").count == 1)
        #expect(rig.inserted.isEmpty)
    }

    @Test func missingEngineKeepsTheRecording() async throws {
        let rig = try Rig(startEngine: { throw TestFailure() })
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        #expect(await rig.result() == .failed(.notTranscribed))
        #expect(rig.folder.files("wav").count == 1)
    }

    @Test func failedInsertionLeavesTheTextInHistory() async throws {
        let rig = try Rig(inserter: FakeInserter(.notInserted(.noTextField)))
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().reply("hello")
        #expect(await rig.result() == .savedToHistoryOnly(.insertionFailed(.noTextField)))
        let entry = try await onlyEntry(rig.history)
        #expect(entry.outcome == .saved)
        #expect(entry.text == "hello")
    }

    @Test func unpluggedMicrophoneStillDeliversWhatWasSaid() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.microphone.fail()  // the key is still held
        let request = await rig.nextRequest()
        #expect(request.sampleCount == 16_000)
        request.reply("hello")
        #expect(await rig.result() == .inserted)
        #expect(try await onlyEntry(rig.history).detail != nil)
    }

    @Test func brokenMicrophoneIsReportedAndLeavesNothingBehind() async throws {
        let rig = try Rig(microphone: FakeMicrophone(isBroken: true))
        rig.session.press()
        #expect(await rig.result() == .failed(.microphoneUnavailable))
        #expect(rig.folder.files("wav").isEmpty)
    }

    /// If history cannot be written, the cursor and the recording are the only
    /// places left for the words. Both must be used.
    @Test func unwritableHistoryStillInsertsAndKeepsTheRecording() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        let request = await rig.nextRequest()
        // A folder where the entry should go makes saving fail, even for root.
        let recording = try #require(rig.folder.files("wav").first)
        let blocker = recording.deletingPathExtension().appendingPathExtension("json")
        try FileManager.default.createDirectory(
            at: blocker.appendingPathComponent("x"), withIntermediateDirectories: true)
        request.reply("hello")
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["hello"])
        #expect(rig.folder.files("wav").count == 1)
    }

    @Test func cleanupThatRemovesEverythingIsNotTrusted() async throws {
        let rig = try Rig(cleanUp: { _ in "" })
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().reply("um")
        await rig.result()
        #expect(rig.inserted == ["um"])
    }

    @Test func transcriptThatMayBeCutOffKeepsItsRecording() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().reply("hello", hitLimit: true)
        #expect(await rig.result() == .inserted)
        #expect(try await onlyEntry(rig.history).mayBeIncomplete)
        #expect(rig.folder.files("wav").count == 1)
    }

    // MARK: - Ending early

    /// A voice no louder than the hiss of the microphone looks just like a quiet
    /// room. The engine would make words up for the room, so it is not asked.
    @Test(arguments: [-65.0, -60, -51])
    func soundThatMayBeAQuietVoiceIsKeptWithoutAskingTheEngine(level: Double) async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(noise(1, level: level))
        rig.session.release()
        #expect(await rig.result() == .savedToHistoryOnly(.noWords))
        #expect(rig.inserted.isEmpty)
        #expect(try await onlyEntry(rig.history).outcome == .noWords)
        let recording = try #require(rig.folder.files("wav").first)
        #expect(try statedSampleCount(recording) == 16_000)
    }

    @Test func aQuietTapLeavesNothingBehind() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(room(0.2))
        rig.session.release()
        #expect(await rig.result() == .failed(.noSpeech))
        #expect(await rig.history.entries().isEmpty)
        #expect(rig.folder.files("wav").isEmpty)
    }

    // MARK: - A microphone that starts late, as in wireless headphones

    /// Someone speaks and lets go before the headphones have switched their microphone
    /// on. The engine would write "Thank you." for what little there is.
    @Test(arguments: [0, 0.5], [[], room(0.1), speech(0.1), speech(0.1) + nothing(0.5)])
    func aMicrophoneThatWasNotReadyIsReportedWithoutAskingTheEngine(
        late: Double, sound: [Int16]
    ) async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(nothing(late) + sound)
        rig.session.release()
        #expect(await rig.result() == .failed(.microphoneNotReady))
        #expect(!rig.wasEngineAsked)
        #expect(rig.inserted.isEmpty)
        // A sound the person made is kept, even one too short to be a word.
        let kept = sound.starts(with: speech(0.1)) ? 1 : 0
        #expect(rig.folder.files("wav").count == kept)
        #expect(await rig.history.entries().count == kept)
    }

    @Test func listeningIsShownOnlyOnceThereIsSoundAndNothingIsCutOff() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(nothing(0.1))
        #expect(await rig.state { _ in true } == .preparing)
        rig.microphone.hear(speech(0.1))
        guard case .listening(let level) = await rig.state({ _ in true }) else {
            Issue.record("still getting ready although there is sound")
            return
        }
        #expect(level > 0.5)
        rig.microphone.hear(speech(0.3))
        rig.session.release()
        let request = await rig.nextRequest()
        #expect(request.sampleCount == 8_000)
        request.reply("hello")
        #expect(await rig.result() == .inserted)
    }

    /// Some headphones send perfect silence whenever nobody speaks, so a short whisper may
    /// be the only sound there is.
    @Test func aShortWhisperAfterALateStartIsTranscribed() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(nothing(0.5) + noise(0.2, level: -42) + nothing(0.2))
        rig.session.release()
        await rig.nextRequest().reply("yes")
        #expect(await rig.result() == .inserted)
    }

    @Test func soundWithoutWordsIsKept() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().reply("  ")
        #expect(await rig.result() == .savedToHistoryOnly(.noWords))
        #expect(rig.folder.files("wav").count == 1)
    }

    /// Room noise makes the engine answer with a stock phrase it is sure of.
    /// Typing that would put words in someone's mouth, so it is not typed, and
    /// the recording stays where they can listen to it and try again.
    @Test func wordsTheEngineDidNotHearAreNotInserted() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().reply("Thank you.", noSpeech: 0.92)
        #expect(await rig.result() == .savedToHistoryOnly(.noWords))
        #expect(rig.inserted.isEmpty)
        #expect(rig.folder.files("wav").count == 1)
    }

    /// `large-v3-turbo` writes this for silence and is sure that somebody spoke.
    @Test(arguments: ["Thank you.", "Thank you. Thank you.", "Oh god.", "."])
    func aStockPhraseWithoutAVoiceIsNotInserted(phrase: String) async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(room(1) + speech(0.1) + room(1))
        rig.session.release()
        await rig.nextRequest().reply(phrase)
        #expect(await rig.result() == .savedToHistoryOnly(.noWords))
        #expect(rig.inserted.isEmpty)
        #expect(rig.folder.files("wav").count == 1)
    }

    @Test(arguments: [-25.0, -52])
    func aSpokenThankYouIsInserted(level: Double) async throws {
        let rig = try Rig()
        await rig.press()
        let answers = rig.answerAll(with: "Thank you.")
        defer { answers.cancel() }
        // At -52 only the loudest moment of the voice stands out, and the rest of it looks
        // like a pause.
        rig.microphone.hear(room(0.5) + voice(0.5, level: level) + room(0.1))
        rig.session.release()
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["Thank you."])
    }

    /// A whisper has no pitch, so no voice is found in it. Its words must still arrive.
    @Test func whisperedWordsAreInserted() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(room(0.5) + quietWord(1) + room(0.1))
        rig.session.release()
        await rig.nextRequest().reply("Thank you for the lovely flowers.")
        #expect(await rig.result() == .inserted)
    }

    @Test func wordsAreInsertedWhenTheEngineHeardSomebodySpeak() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().reply("hello", noSpeech: 0.1)
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["hello"])
    }

    @Test func veryShortPressInsertsNothingButKeepsASound() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(0.2))
        rig.session.release()
        #expect(await rig.result() == .savedToHistoryOnly(.tooShort))
        #expect(rig.inserted.isEmpty)
        #expect(rig.folder.files("wav").count == 1)
    }

    @Test(arguments: [true, false])
    func cancelledDictationIsKeptAndNotInserted(whileProcessing: Bool) async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        if whileProcessing {
            rig.session.release()
            _ = await rig.nextRequest()
        }
        rig.session.cancel()
        #expect(await rig.result() == .savedToHistoryOnly(.cancelled))
        #expect(rig.inserted.isEmpty)
        #expect(try await onlyEntry(rig.history).outcome == .cancelled)
        #expect(rig.folder.files("wav").count == 1)
        #expect(rig.started.value.withLock { $0.allSatisfy(\.isStopped) })
    }

    // MARK: - The next dictation begins while the last one is still being processed

    /// Says something, lets go, and returns what the engine is then asked.
    private func dictate(in rig: Rig) async -> FakeEngine.Request {
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        return await rig.nextRequest()
    }

    /// - Parameter releasedFirst: the second key press is over before the first text arrives.
    @Test(arguments: [true, false])
    func wordsSaidWhileTheLastTextIsPreparedAreNotLost(releasedFirst: Bool) async throws {
        let rig = try Rig()
        let first = await dictate(in: rig)
        await rig.press()
        rig.microphone.hear(speech(1.2))
        if releasedFirst {
            rig.session.release()
            await rig.state { $0 == .processing }
        }
        // Two engines at once would need twice the memory.
        #expect(rig.started.value.withLock { $0.count } == 1)
        first.reply("first")
        #expect(await rig.result() == .inserted)
        if !releasedFirst { rig.session.release() }

        let second = await rig.nextRequest()
        #expect(second.sampleCount == 19_200)
        #expect(first.engine.isStopped)
        second.reply("second")
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["first", "second"])
        #expect(await rig.history.entries().count == 2)
        #expect(await rig.session.isIdle)
    }

    /// The pill shows the newest dictation, so it has to know whose result arrives.
    @Test func everyUpdateNamesItsDictation() async throws {
        let rig = try Rig()
        let first = await dictate(in: rig)
        #expect(rig.session.press() == 2)
        for await update in rig.session.updates where update.dictation == 2 { break }
        first.reply("first")
        for await update in rig.session.updates where update.state.isFinal {
            #expect(update == DictationUpdate(dictation: 1, state: .inserted))
            break
        }
        rig.session.cancel()
        for await update in rig.session.updates where update.state.isFinal {
            #expect(update.dictation == 2)
            break
        }
    }

    /// Cancelling what is being said must not take back what was said before.
    @Test func cancellingTheNewDictationKeepsTheOneBefore() async throws {
        let rig = try Rig()
        let first = await dictate(in: rig)
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.cancel()
        await rig.state { $0 == .processing }
        first.reply("first")
        #expect(await rig.result() == .inserted)
        #expect(await rig.result() == .savedToHistoryOnly(.cancelled))
        #expect(rig.inserted == ["first"])
        #expect(rig.started.value.withLock { $0.count } == 1)
    }

    @Test func quittingKeepsBothRecordings() async throws {
        let rig = try Rig()
        _ = await dictate(in: rig)
        await rig.press()
        rig.microphone.hear(speech(2))
        await rig.session.quit()
        let disk = try rig.folder.copy()
        let next = try HistoryStore(directory: disk.url, clock: rig.clock)
        let entries = await next.entries()
        #expect(entries.map(\.duration).sorted() == [1, 2])
        #expect(entries.allSatisfy { $0.outcome == .notTranscribed })
        #expect(rig.inserted.isEmpty)
    }

    /// Live Stream Mode types at once, but not in front of the text before it.
    @Test func aLiveStreamWaitsForTheTextBefore() async throws {
        let rig = try Rig()
        let first = await dictate(in: rig)
        await rig.goLive()
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.state { $0 == .processing }
        #expect(rig.started.value.withLock { $0.count } == 1)
        first.reply("first")
        await rig.nextRequest().reply("second")
        #expect(await rig.result() == .inserted)
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["first", "second"])
    }

    @Test(arguments: [true, false])
    func quittingKeepsTheRecordingAndStopsTheEngine(whileProcessing: Bool) async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(1))
        if whileProcessing {
            rig.session.release()
            _ = await rig.nextRequest()
        }
        await rig.session.quit()
        // Checked as the next launch would see it.
        let disk = try rig.folder.copy()
        let next = try HistoryStore(directory: disk.url, clock: rig.clock)
        let entry = try await onlyEntry(next)
        #expect(entry.outcome == .notTranscribed)
        #expect(entry.duration == 1)
        #expect(rig.inserted.isEmpty)
        #expect(rig.started.value.withLock { $0.allSatisfy(\.isStopped) })
    }

    // MARK: - Crashes

    /// Copies the folder at each stage, as if Cadence had been killed there, and
    /// opens the copy as the next launch would.
    @Test func wordsSurviveACrashAtEveryStage() async throws {
        let folder = try TemporaryFolder()
        let duringInsertion = Locked<TemporaryFolder?>(nil)
        let rig = try Rig(
            inserter: FakeInserter(beforeInserting: {
                let copy = try? folder.copy()
                duringInsertion.value.withLock { $0 = copy }
            }), folder: folder)

        await rig.press()
        // Exactly the pause a draft needs, so all of it is on disk by then.
        rig.microphone.hear(speech(1) + room(0.3))
        let draft = await rig.nextRequest()
        let duringDraft = try folder.copy()
        rig.microphone.hear(speech(0.5))
        rig.session.release()
        draft.reply("hello")
        let whole = await rig.nextRequest()
        let duringTranscription = try folder.copy()
        whole.reply("hello again")
        await rig.result()

        for (crash, duration) in [(duringDraft, 1.3), (duringTranscription, 1.8)] {
            let store = try HistoryStore(directory: crash.url, clock: rig.clock)
            let entry = try await onlyEntry(store)
            #expect(entry.outcome == .notTranscribed)
            #expect(entry.duration == duration)
            let recording = try #require(await store.recording(entry.id))
            #expect(try statedSampleCount(recording) == Int((duration * 16_000).rounded()))
            #expect(crash.files("draft").isEmpty)
        }

        let crash = try #require(duringInsertion.value.withLock { $0 })
        let store = try HistoryStore(directory: crash.url, clock: rig.clock)
        let entry = try await onlyEntry(store)
        #expect(entry.text == "hello again")
        #expect(entry.outcome == .saved)
        #expect(crash.files("wav").isEmpty)
    }

    /// Everything real except the microphone, cursor and speech model.
    @Test func worksWithARealEngineProcess() async throws {
        let clock = SystemClock()
        let rig = try Rig(startEngine: {
            try EngineProcess(
                executable: FakeEngineScript.url, model: URL(fileURLWithPath: "/normal"),
                clock: clock)
        })
        await rig.press()
        rig.microphone.hear(speech(1))
        rig.session.release()
        #expect(await rig.result() == .inserted)
        // The fake engine answers with the path it was given.
        #expect(rig.inserted.first?.hasSuffix(".wav") == true)
    }
}

/// An audio file as the app would hand it over: already converted.
private func droppedFile(in rig: Rig, seconds: Double = 2) throws -> URL {
    let url = rig.history.newImportURL()
    let file = try RecordingFile(creating: url)
    try file.append(speech(seconds))
    try file.finish()
    return url
}

@Test func aDroppedFileIsSavedToHistoryAndNotInserted() async throws {
    let rig = try Rig(cleanUp: { $0.uppercased() })
    let url = try droppedFile(in: rig)
    let transcribed = Task { try await rig.session.transcribeFile(url) }
    await rig.nextRequest().reply("hello", hitLimit: true)
    let entry = try #require(try await transcribed.value)

    #expect(entry.text == "HELLO")
    #expect(entry.mayBeIncomplete)
    #expect(await rig.history.entry(entry.id) == entry)
    #expect(rig.inserted.isEmpty)
    #expect(await rig.session.isIdle)
}

@Test func dictationGoesFirstAndTheFileIsStartedOver() async throws {
    let rig = try Rig()
    let url = try droppedFile(in: rig, seconds: 90)
    let transcribed = Task { try await rig.session.transcribeFile(url) }
    let first = await rig.nextRequest()

    await rig.press()
    #expect(first.engine.isStopped)
    rig.microphone.hear(speech(1))
    rig.session.release()
    await rig.nextRequest().reply("dictated")
    await rig.result()

    // The whole file again, with a fresh engine.
    let again = await rig.nextRequest()
    #expect(again.sampleCount == first.sampleCount)
    again.reply("from the file")

    #expect(try await transcribed.value?.text == "from the file")
    #expect(rig.inserted == ["dictated"])
}

@Test func aCancelledFileLeavesNoEntry() async throws {
    let rig = try Rig()
    let url = try droppedFile(in: rig)
    let transcribed = Task { try await rig.session.transcribeFile(url) }
    let request = await rig.nextRequest()
    await rig.session.cancelFile()

    await #expect(throws: CancellationError.self) { _ = try await transcribed.value }
    #expect(request.engine.isStopped)
    #expect(await rig.history.entries().isEmpty)
}
