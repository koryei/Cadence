import Foundation
import Testing

@testable import CadenceCore

/// Dictations that are transcribed clause by clause while the key is held. The real rules
/// for the text are in `CadenceFormatting`. Here a clause may end in a full stop, and one
/// that begins with "and" belongs to the one before it.
@Suite(.timeLimit(.minutes(1)))
struct ClauseTests {
    /// - Parameter enoughContext: in seconds. With 0, every good cut is final at once.
    private func rig(enoughContext: Double = 0) throws -> Rig {
        var policy = DraftPolicy()
        policy.enoughContext = samples(enoughContext)
        return try Rig(
            clauseRules: ClauseRules(
                mayEnd: { $0.hasSuffix(".") },
                join: { $1.hasPrefix("and") ? nil : $0 + " " + $1 }),
            draftPolicy: policy)
    }

    /// Says something, pauses, and returns what the engine is then asked.
    private func say(_ seconds: Double, in rig: Rig) async -> FakeEngine.Request {
        rig.microphone.hear(speech(seconds) + room(0.5))
        return await rig.nextRequest()
    }

    /// Lets the session take in an answer before more is said.
    private func answer(
        _ request: FakeEngine.Request, _ text: String, hitLimit: Bool = false, in rig: Rig
    ) async {
        request.reply(text, hitLimit: hitLimit)
        while !rig.folder.files("draft").isEmpty { await Task.yield() }
    }

    private func samples(_ seconds: Double) -> Int { Int((seconds * 16_000).rounded()) }

    @Test func onlyTheLastClauseIsLeftAtTheRelease() async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        let second = await say(1, in: rig)
        // The rest of the first pause is silence, so most of it is left out.
        #expect((samples(1.3)...samples(1.7)).contains(second.sampleCount))
        await answer(second, "Two.", in: rig)
        rig.microphone.hear(speech(1))
        rig.session.release()
        let last = await rig.nextRequest()
        #expect((samples(1)...samples(1.4)).contains(last.sampleCount))
        last.reply("Three.")
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["One. Two. Three."])
        let timings = try #require(await rig.history.entries().first).timings
        #expect(timings.clauses == 3 && !timings.usedDraft)
        #expect(rig.folder.files("draft").isEmpty && rig.folder.files("wav").isEmpty)
    }

    /// The model hears better with more of the sentence, and while the key is held there is
    /// time for that. So there is one cut, at the last good pause, and not one at each.
    @Test(arguments: [("One and two.", 4.0), ("One and two,", 2.5)])
    func onlyTheLastGoodPauseIsCut(second: String, secondsDone: Double) async throws {
        let rig = try rig(enoughContext: 10)
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        let both = await say(1, in: rig)
        #expect(both.sampleCount > samples(3.5))
        await answer(both, second, in: rig)
        rig.microphone.hear(speech(1))
        rig.session.release()
        let last = await rig.nextRequest()
        let left = 5 - secondsDone
        #expect((samples(left - 0.2)...samples(left + 0.3)).contains(last.sampleCount))
        last.reply("The end.")
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == [(secondsDone == 4 ? second : "One.") + " The end."])
    }

    @Test func aLongPieceIsNotTranscribedAgain() async throws {
        let rig = try rig(enoughContext: 2)
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        let second = await say(1, in: rig)
        #expect(second.sampleCount < samples(1.8))
        await answer(second, "Two.", in: rig)
        rig.session.release()
        await rig.result()
        #expect(rig.inserted == ["One. Two."])
    }

    /// The pieces sent to the engine must hold every sound that is not certain silence.
    @Test func noSoundFallsBetweenTwoClauses() async throws {
        let rig = try rig()
        await rig.press()
        let first = await say(2, in: rig)
        await answer(first, "One.", in: rig)
        // A word so quiet that it looks like a pause comes before the next loud one.
        rig.microphone.hear(quietWord() + speech(1))
        rig.session.release()
        let last = await rig.nextRequest()
        // Up to the cut in the pause there was 2.3 s. The quiet word begins at 2.5 s.
        #expect(last.sampleCount >= samples(0.3 + 1) && first.sampleCount >= samples(2.3))
        last.reply("Please two.")
        await rig.result()
        #expect(rig.inserted == ["One. Please two."])
    }

    @Test func nothingIsLeftToDoAfterAPause() async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        await answer(await say(1, in: rig), "Two.", in: rig)
        rig.session.release()
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["One. Two."])
        #expect(try #require(await rig.history.entries().first).timings.usedDraft)
    }

    /// Released while the second clause is still being transcribed.
    @Test func aClauseInProgressIsWaitedForAndNotRepeated() async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        let second = await say(1, in: rig)
        rig.session.release()
        await rig.state { $0 == .processing }
        second.reply("Two.")
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["One. Two."])
    }

    /// Each of these may have lost or made up words, so nothing may be built on it.
    @Test(arguments: [
        ("He came in a cart. Of his success, he came in a cart.", false),
        ("They have become types in nature, forms of men and men.", false),
        ("They walked down the road, down the road.", false),
        ("unfinished", false), ("One.", true), ("", false), ("Thank you.", false),
        ("a b c d e f g h i j k l m n o p q r s t u v w x y z.", false),
    ])
    func aDoubtfulClauseIsHeardAgainWithTheNext(text: String, hitLimit: Bool) async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), text, hitLimit: hitLimit, in: rig)
        let again = await say(1, in: rig)
        #expect(again.sampleCount > samples(3.5))
        await answer(again, "All of it.", in: rig)
        rig.session.release()
        await rig.result()
        #expect(rig.inserted == ["All of it."])
    }

    /// The text shows only afterwards that the cut was wrong. While the key is held, both
    /// sides are transcribed again together.
    @Test func aBadSeamIsRepairedWhileTheKeyIsHeld() async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        await answer(await say(1, in: rig), "and two.", in: rig)
        rig.microphone.hear(room(0.2))
        let both = await rig.nextRequest()
        #expect(both.sampleCount > samples(3.5))
        await answer(both, "One and two.", in: rig)
        rig.session.release()
        await rig.result()
        #expect(rig.inserted == ["One and two."])
    }

    /// At the release there is no more time for anything clever: the whole recording.
    @Test(arguments: ["and two.", "", "Thank you."])
    func aBadLastClauseLeadsToTheWholeRecording(text: String) async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().reply(text)
        let whole = await rig.nextRequest()
        #expect(whole.sampleCount == samples(3.5))
        whole.reply("One and two.")
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["One and two."])
        #expect(try #require(await rig.history.entries().first).timings.clauses == nil)
    }

    @Test(arguments: [EngineError.exited, .timedOut])
    func anEngineThatFailsInTheLastClauseStillGivesAllWords(error: EngineError) async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        rig.microphone.hear(speech(1))
        rig.session.release()
        await rig.nextRequest().fail(error)
        await rig.nextRequest().fail(error)
        let whole = await rig.nextRequest()
        #expect(whole.sampleCount == samples(3.5))
        whole.reply("One. Two.")
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["One. Two."])
    }

    /// A single word is misheard easily without the words around it.
    @Test func aShortWordIsHeardTogetherWithTheClauseBefore() async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        rig.microphone.hear(speech(0.3))
        rig.session.release()
        let whole = await rig.nextRequest()
        #expect(whole.sampleCount == samples(2.8))
        whole.reply("One please.")
        await rig.result()
        #expect(rig.inserted == ["One please."])
    }

    /// In a loud room a gap between words is no real pause, and a cut could split a word.
    @Test func aCutOutsideARealPauseIsRefused() async throws {
        let rig = try rig()
        await rig.press()
        rig.microphone.hear(speech(2) + noise(0.5, level: -44))
        await answer(await rig.nextRequest(), "One.", in: rig)
        rig.microphone.hear(speech(1))
        rig.session.release()
        let whole = await rig.nextRequest()
        #expect(whole.sampleCount == samples(3.5))
        whole.reply("One two.")
        await rig.result()
        #expect(rig.inserted == ["One two."])
    }

    @Test func cancellingBetweenClausesInsertsNothingAndKeepsTheRecording() async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        _ = await say(1, in: rig)
        rig.session.cancel()
        #expect(await rig.result() == .savedToHistoryOnly(.cancelled))
        #expect(rig.inserted.isEmpty)
        #expect(rig.folder.files("wav").count == 1 && rig.folder.files("draft").isEmpty)
        #expect(rig.started.value.withLock { $0.allSatisfy(\.isStopped) })
    }

    /// A clause is never typed by Live Stream Mode, which makes its own cuts.
    @Test func switchingToLiveStreamAfterAClauseTypesEverythingOnce() async throws {
        let rig = try rig()
        await rig.press()
        await answer(await say(2, in: rig), "One.", in: rig)
        rig.session.goLive(in: 7)
        await rig.session.waitUntilLive()
        rig.microphone.hear(speech(1) + room(0.8))
        let phrase = await rig.nextRequest()
        #expect(phrase.sampleCount > samples(3.5))
        phrase.reply("One. Two.")
        rig.session.release()
        #expect(await rig.result() == .inserted)
        #expect(rig.inserted == ["One. Two."])
    }
}
