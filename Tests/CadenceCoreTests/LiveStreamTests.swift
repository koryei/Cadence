import Foundation
import Testing

@testable import CadenceCore

/// Live Stream Mode: phrases are typed while the person is still speaking.
@Suite(.timeLimit(.minutes(1)))
struct LiveStreamTests {
    /// Long enough to be typed on its own, with the pause that ends it.
    private let phrase = speech(1.5) + room(0.8)

    private func onlyEntry(_ store: HistoryStore) async throws -> HistoryEntry {
        let entries = await store.entries()
        try #require(entries.count == 1)
        return entries[0]
    }

    private func finished(_ rig: Rig) async -> DictationState {
        rig.session.release()
        return await rig.result()
    }

    @Test func phrasesAreTypedInOrderWhileThePersonSpeaks() async throws {
        let rig = try Rig()
        await rig.press()
        // Said before the second tap.
        rig.microphone.hear(speech(0.5))
        rig.session.goLive(in: 7)
        await rig.session.waitUntilLive()
        rig.microphone.hear(speech(1) + room(0.8))
        let first = await rig.nextRequest()
        #expect(first.sampleCount >= 24_000)
        first.reply("one")
        rig.microphone.hear(phrase)
        // By the time the second phrase is with the engine, the first is typed.
        let second = await rig.nextRequest()
        #expect(rig.inserted == ["one"])
        // Still being transcribed when the person taps to finish.
        rig.microphone.hear(speech(0.5))
        rig.session.release()
        await rig.state { $0 == .processing }
        second.reply("two")
        await rig.nextRequest().reply("three")

        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["one", " two", " three"])
        let entry = try await onlyEntry(rig.history)
        #expect(entry.text == "one two three")
        #expect(entry.outcome == .inserted)
        #expect(!entry.mayBeIncomplete)
        #expect(rig.folder.files("wav").isEmpty && rig.folder.files("draft").isEmpty)
        #expect(rig.started.value.withLock { $0.count == 1 && $0[0].isStopped })
    }

    /// The engine ends a draft when a phrase arrives. That must not count as a broken engine,
    /// because replacing it would also end the phrase.
    @Test func goingLiveDuringADraftKeepsTheEngine() async throws {
        let rig = try Rig()
        await rig.press()
        rig.microphone.hear(speech(0.5) + room(0.4))
        let draft = await rig.nextRequest()
        rig.session.goLive(in: 7)
        await rig.session.waitUntilLive()
        #expect(draft.engine.abandonedDrafts.withLock { $0 } == 1)
        draft.fail(.reported("the draft was abandoned"))
        rig.microphone.hear(phrase)
        let first = await rig.nextRequest()
        #expect(first.engine === draft.engine)
        first.reply("one")
        rig.session.release()
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["one"])
        #expect(rig.started.value.withLock { $0.count } == 1)
    }

    /// The double tap can be over before wireless headphones have switched on.
    @Test func aMicrophoneThatStartsLateLosesNothingItHeard() async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(nothing(0.5) + phrase)
        await rig.nextRequest().reply("one")
        #expect(await finished(rig) == .inserted)
        #expect(rig.inserted == ["one"])
    }

    @Test func aMicrophoneThatWasNeverReadyIsReportedWithoutAskingTheEngine() async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(nothing(0.5) + speech(0.1))
        #expect(await finished(rig) == .failed(.microphoneNotReady))
        #expect(!rig.wasEngineAsked)
        #expect(rig.inserted.isEmpty)
        #expect(rig.folder.files("wav").count == 1)
    }

    @Test func aStretchOfSilenceEndsTheSession() async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("one")
        // Thinking for a while is fine, and the long pause is not transcribed.
        rig.microphone.hear(room(25) + phrase)
        let second = await rig.nextRequest()
        #expect(second.sampleCount < 3 * 16_000)
        second.reply("two")
        rig.microphone.hear(room(31))
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["one", " two"])
    }

    // MARK: - When text cannot be typed

    @Test func phrasesWaitWhileAnotherAppIsInFront() async throws {
        let rig = try Rig()
        rig.inserter.phraseResults.withLock { $0 = [.notSent(.otherAppInFront)] }
        await rig.goLive()
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("one")
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("two")
        #expect(await finished(rig) == .inserted)
        #expect(rig.inserted == ["one two"])
    }

    /// Sending it again might write it twice, and going on would hide the gap.
    @Test(arguments: [PhraseResult.uncertain(.rejectedByApp), .notSent(.otherAppInFront)])
    func whatWasNotTypedIsInHistory(answer: PhraseResult) async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.inserter.phraseResults.withLock { $0 = [.inserted] + Array(repeating: answer, count: 9) }
        for word in ["one", "two", "three"] {
            rig.microphone.hear(phrase)
            await rig.nextRequest().reply(word)
        }
        guard case .savedToHistoryOnly(.insertionFailed) = await finished(rig) else {
            Issue.record("The person was not told")
            return
        }
        #expect(rig.inserted == ["one"])
        let entry = try await onlyEntry(rig.history)
        #expect(entry.text == "one two three")
        #expect(entry.outcome == .saved)
        let left = rig.inserter.phraseResults.withLock { $0.count }
        // Uncertain: the first refusal was also the last attempt.
        if case .uncertain = answer { #expect(left == 8) }
    }

    // MARK: - Failures

    @Test func aPhraseThatFailsKeepsTheWholeRecording() async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("one")
        rig.microphone.hear(phrase)
        // The engine and its replacement both fail.
        for _ in 1...2 { await rig.nextRequest().fail(.exited) }
        rig.microphone.hear(phrase)
        #expect(await finished(rig) == .failed(.notTranscribed))
        #expect(rig.inserted == ["one"])

        let entry = try await onlyEntry(rig.history)
        #expect(entry.text == "one")
        #expect(entry.mayBeIncomplete)
        async let retried = rig.session.retry(entry.id)
        let whole = await rig.nextRequest()
        #expect(whole.sampleCount == 3 * phrase.count)
        whole.reply("one two three")
        #expect(try await retried.text == "one two three")
        #expect(rig.folder.files("wav").isEmpty)
    }

    /// Copies the folder during the second phrase, as if Cadence were killed there.
    @Test func aCrashKeepsTypedWordsAndTheRecording() async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("one")
        rig.microphone.hear(phrase)
        let second = await rig.nextRequest()
        // Its own recording is still growing, so it cannot be transcribed yet.
        let running = try await onlyEntry(rig.history)
        await #expect(throws: DictationSession.RetryError.self) {
            try await rig.session.retry(running.id)
        }
        let disk = try rig.folder.copy()
        second.reply("two")
        _ = await finished(rig)

        let next = try HistoryStore(directory: disk.url, clock: rig.clock)
        let entry = try await onlyEntry(next)
        #expect(entry.text == "one")
        #expect(entry.mayBeIncomplete)
        let recording = try #require(await next.recording(entry.id))
        #expect(try RecordingFile.repair(recording) >= phrase.count + 24_000)
        #expect(disk.files("draft").isEmpty)
    }

    @Test(arguments: [true, false])
    func stoppingEarlyLeavesTypedTextAlone(quits: Bool) async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("one")
        rig.microphone.hear(phrase)
        _ = await rig.nextRequest()
        if quits { await rig.session.quit() } else { rig.session.cancel() }
        await rig.result()
        #expect(rig.inserted == ["one"])
        let entry = try await onlyEntry(rig.history)
        #expect(entry.text == "one")
        #expect(entry.outcome == (quits ? .saved : .cancelled))
        #expect(rig.folder.files("wav").count == 1)
    }

    /// Typed after a hole, "send it" and "do not send it" can look the same.
    @Test(arguments: [("", false), ("two", true)])
    func nothingIsTypedAfterMissingWords(answer: String, hitLimit: Bool) async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("one")
        rig.microphone.hear(phrase + phrase)
        await rig.nextRequest().reply(answer, hitLimit: hitLimit)
        rig.session.release()
        // Without a gap, or while it is not yet known, the third phrase is asked for.
        if hitLimit { await rig.nextRequest().reply("three") }
        #expect(await rig.result() == .failed(.notTranscribed))
        #expect(rig.inserted == (hitLimit ? ["one", " two"] : ["one"]))
        #expect(try await onlyEntry(rig.history).mayBeIncomplete)
        #expect(rig.folder.files("wav").count == 1)
    }

    @Test func aMicrophoneThatFailsIsReported() async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("one")
        rig.microphone.hear(speech(0.5))
        rig.microphone.fail()
        await rig.nextRequest().reply("two")
        #expect(await rig.result() == .failed(.microphoneUnavailable))
        #expect(rig.inserted == ["one", " two"])
        #expect(try await onlyEntry(rig.history).mayBeIncomplete)
    }

    @Test func aLostEndDoesNotHoldUpPhrasesBeforeIt() async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(phrase)
        let first = await rig.nextRequest()
        rig.microphone.hear(phrase + speech(0.5))
        while rig.folder.files("draft").count < 2 { await Task.yield() }
        // The third phrase cannot be written: something is in its place.
        let recording = try #require(rig.folder.files("wav").first)
        let id = try #require(UUID(uuidString: recording.deletingPathExtension().lastPathComponent))
        try FileManager.default.createDirectory(
            at: rig.history.phraseURL(id, number: 3), withIntermediateDirectories: true)
        rig.session.release()
        await rig.state { $0 == .processing }
        first.reply("one")
        await rig.nextRequest().reply("two")
        #expect(await rig.result() == .failed(.notTranscribed))
        #expect(rig.inserted == ["one", " two"])
    }

    // MARK: - Noise

    /// For a click, the engine writes "Okay. Okay. Okay." and says it is unsure.
    /// The closing tap makes such a sound. If it might have been a word after all, the
    /// recording stays.
    @Test(arguments: [true, false])
    func aClickAtTheEndIsNotTyped(isPlausible: Bool) async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(speech(0.1) + room(1) + phrase)
        let first = await rig.nextRequest()
        #expect(first.sampleCount > phrase.count)
        first.reply("of course", noSpeech: 0.7)
        rig.microphone.hear(speech(0.1))
        rig.session.release()
        let words = Array(repeating: "Okay.", count: isPlausible ? 1 : 30)
        await rig.nextRequest().reply(words.joined(separator: " "), noSpeech: 0.64)
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["of course"])
        #expect(rig.folder.files("wav").count == (isPlausible ? 1 : 0))
    }

    /// Typing stops after missing words, but not after a phrase nobody said.
    @Test func aStockPhraseInAPauseIsLeftOutAndTypingGoesOn() async throws {
        let rig = try Rig()
        await rig.goLive()
        for answer in ["one", "Thank you.", "two"] {
            rig.microphone.hear(phrase)
            await rig.nextRequest().reply(answer)
        }
        #expect(await finished(rig) == .inserted)
        #expect(rig.inserted == ["one", " two"])
        // It may have been whispered after all.
        #expect(try await onlyEntry(rig.history).mayBeIncomplete)
        #expect(rig.folder.files("wav").count == 1)
    }

    // MARK: - Where and whether to type

    @Test func withoutAKnownAppNothingIsTyped() async throws {
        let rig = try Rig()
        await rig.goLive(in: nil)
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("one")
        #expect(await finished(rig) == .savedToHistoryOnly(.insertionFailed(.noTextField)))
        #expect(rig.inserted.isEmpty)
        #expect(try await onlyEntry(rig.history).text == "one")
    }

    /// The app is slow to describe its field, and Esc is pressed in the meantime.
    @Test func escapeTakesBackAPhraseOnItsWay() async throws {
        let (arrived, arrive) = AsyncStream.makeStream(of: Void.self)
        let (answers, answer) = AsyncStream.makeStream(of: Void.self)
        let rig = try Rig(
            inserter: FakeInserter(beforeInserting: {
                arrive.yield()
                for await _ in answers { return }
            }))
        await rig.goLive()
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("one")
        for await _ in arrived { break }
        rig.session.cancel()
        await rig.state { $0 == .processing }
        answer.yield()
        #expect(await rig.result() == .savedToHistoryOnly(.cancelled))
        #expect(rig.inserted.isEmpty)
        #expect(try await onlyEntry(rig.history).text == "one")
    }

    /// A click is not a phrase. It stays with the words that follow.
    @Test(arguments: [(2.0, 0.5, false), (2.0, 0.8, true), (0.4, 0.8, true), (26.0, 0.4, false), (0.1, 2.0, false)])
    func onlyThePauseEndsAPhrase(spoken: Double, pause: Double, ends: Bool) {
        var silence = SilenceTracker()
        silence.append(room(0.1) + speech(spoken) + room(pause))
        #expect(
            PhrasePolicy().endsPhrase(silence, speechSamples: silence.speechSampleCount) == ends)
    }

    /// A phrase is typed for good, so the soft middle of a quiet sentence must not end it.
    @Test func softSoundsDoNotEndAQuietPhrase() {
        var silence = SilenceTracker()
        func hasEnded() -> Bool {
            PhrasePolicy().endsPhrase(silence, speechSamples: silence.speechSampleCount)
        }
        silence.append(room(1) + noise(0.5, level: -48))
        for _ in 0..<4 { silence.append(noise(0.2, level: -53)) }
        #expect(!hasEnded())
        silence.append(room(0.8))
        #expect(hasEnded())
    }

    /// Faint music or a distant voice would be typed otherwise.
    @Test func softSoundsAloneAreNotAPhrase() {
        var silence = SilenceTracker()
        for _ in 0..<5 { silence.append(room(1) + noise(0.3, level: -53)) }
        silence.append(room(1))
        #expect(silence.speechSampleCount == 0)
        #expect(!PhrasePolicy().endsPhrase(silence, speechSamples: 16_000))
    }

    @Test func forgettingOldSoundKeepsTheStrictAnswerStrict() {
        var silence = SilenceTracker()
        silence.append(speech(1) + room(1))
        silence.forget(before: 24_000)
        #expect(silence.isOnlySilence(since: 24_000))
        #expect(!silence.isOnlySilence(since: 0))
        silence.append(speech(0.5))
        #expect(silence.lastSpeechEnd == 40_000)
        #expect(!silence.isOnlySilence(since: 24_000))
    }
}
