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
        rig.session.goLive()
        await rig.inserter.waitUntilLive()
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

    // MARK: - Noise

    /// For a click, the engine writes "Okay. Okay. Okay." and says it is unsure.
    /// If it might have been a word after all, the recording stays.
    @Test(arguments: [true, false])
    func clicksAreNotTypedButQuietWordsAre(isPlausible: Bool) async throws {
        let rig = try Rig()
        await rig.goLive()
        rig.microphone.hear(speech(0.1) + room(1.6))
        let words = Array(repeating: "Okay.", count: isPlausible ? 1 : 30)
        await rig.nextRequest().reply(words.joined(separator: " "), noSpeech: 0.64)
        rig.microphone.hear(speech(0.1) + room(1.6))
        await rig.nextRequest().reply("yes", noSpeech: 0.3)
        rig.microphone.hear(phrase)
        await rig.nextRequest().reply("of course", noSpeech: 0.7)
        #expect(await finished(rig) == .inserted)
        #expect(rig.inserted == ["yes", " of course"])
        #expect(rig.folder.files("wav").count == (isPlausible ? 1 : 0))
    }

    /// Only a longer pause is likely to be the end of a sentence.
    @Test(arguments: [(2.0, 0.5, false), (2.0, 0.8, true), (25.0, 0.4, true)])
    func aShortPauseOnlyEndsALongPhrase(spoken: Double, pause: Double, ends: Bool) {
        var silence = SilenceTracker()
        silence.append(room(0.1) + speech(spoken) + room(pause))
        #expect(PhrasePolicy().endsPhrase(silence, from: 0) == ends)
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
