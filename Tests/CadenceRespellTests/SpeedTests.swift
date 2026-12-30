import Testing

@testable import CadenceRespell

#if DEBUG
    private let isOptimisedBuild = false
#else
    private let isOptimisedBuild = true
#endif

/// Thirty words of the kind people dictate, with the names left as the model
/// would have written them.
private let sentence = """
    it is hard to say why the build failed on the payment service but clawed code wrote the retry logic in the queue handler again this morning honestly and quickly
    """

/// The same length, with no name in it. This is the case that costs the most,
/// because every word pair is looked up and none of them is found.
private let plainSentence = """
    the meeting moved to thursday because the room was booked and half the team was away at a conference so we pushed the review to next week and sent notes
    """

private func fastest(_ runs: Int, _ body: () -> Void) -> Duration {
    let clock = ContinuousClock()
    return (0..<runs).map { _ in clock.measure(body) }.min()!
}

@Test("Respells 30 words in under 1 ms", .enabled(if: isOptimisedBuild, "Needs -c release"))
func isFast() {
    let lexicon = try! Lexicon.bundled()
    let respeller = Respeller(lexicon: lexicon)
    #expect(sentence.split(separator: " ").count == 30)

    // A warm-up run, so the first pass does not pay for anything lazily made.
    _ = respeller.respell(sentence)

    // Nothing in the second one is a name, so it must come back untouched.
    #expect(respeller.respell(plainSentence) == plainSentence)
    #expect(respeller.respell(sentence).contains("Claude Code"))

    let named = fastest(200) { _ = respeller.respell(sentence) }
    let plain = fastest(200) { _ = respeller.respell(plainSentence) }
    let load = fastest(5) { _ = try! Lexicon.bundled() }

    print("RESPELL named \(named) plain \(plain) lexicon-load \(load)")

    #expect(named < .milliseconds(1), "\(named)")
    #expect(plain < .milliseconds(1), "\(plain)")
    // The load happens once, when the app starts, and is not in the budget for
    // a dictation, but it must not be so slow that starting the app notices.
    #expect(load < .milliseconds(50), "\(load)")
}

@Test("Sixty words still fit in under 2 ms", .enabled(if: isOptimisedBuild, "Needs -c release"))
func isFastOnLongerText() {
    let respeller = Respeller(lexicon: try! Lexicon.bundled())
    let text = sentence + " " + sentence
    _ = respeller.respell(text)
    let longest = fastest(100) { _ = respeller.respell(text) }
    print("RESPELL sixty \(longest)")
    #expect(longest < .milliseconds(2), "\(longest)")
}
