import CadenceFormatting
import Testing

#if DEBUG
    private let isOptimisedBuild = false
#else
    private let isOptimisedBuild = true
#endif

/// About 100 words that fire every rule, so the measurement covers the whole
/// engine rather than one easy path.
private let dictation =
    "Um, so, the the invoice came to four thousand three hundred dollars, wait no, "
    + "three thousand two hundred dollars. Did you, did you send it on March fifth at "
    + "three thirty PM? We need fifteen percent more, and a hundred percent of the "
    + "details. It rained. We went home early because the meeting was cancelled. "
    + "Please send it to Bob, wait no, Alice by twenty five days from now, new paragraph, "
    + "thanks for your help with all of this, we could not have done it without you, "
    + "and I hope the next one is easier for everyone involved in it."

/// Formatting shares a dictation's 500 ms budget with transcription, cleanup and
/// insertion, so it has to cost almost nothing. Only the optimised build is
/// timed, because that is what people run. The fastest of several runs is used,
/// so a busy machine is unlikely to fail it.
///
/// The ceiling is deliberately loose. Measured on an idle x86_64 Linux machine
/// the fastest run costs about 0.9 ms for these 115 words; the test exists to
/// catch a rule that starts scanning the whole text once per word, which is how
/// an early version of this engine cost 33 ms and would have been felt.
@Test("Formats 100 words in under 3 ms", .enabled(if: isOptimisedBuild, "Needs -c release"))
func isFast() {
    #expect(dictation.split(separator: " ").count >= 100)

    let clock = ContinuousClock()
    let fastest = (0..<30).map { _ in
        clock.measure { _ = TranscriptFormatter.format(dictation) }
    }.min()!
    #expect(fastest < .milliseconds(3), "took \(fastest)")
}
