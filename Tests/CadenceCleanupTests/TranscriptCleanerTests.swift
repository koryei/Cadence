import CadenceCleanup
import Testing

struct Example: CustomTestStringConvertible {
    let input: String
    let expected: String
    var testDescription: String { input.debugDescription }

    init(_ input: String, _ expected: String) {
        self.input = input
        self.expected = expected
    }

    /// Text that must come out exactly as it went in.
    init(unchanged text: String) { self.init(text, text) }
}

private let hesitations = [
    Example("Um, I think it works.", "I think it works."),
    Example("I, um, think it, uh, works.", "I think it, works."),
    Example("We ummm need uhh the uhm red erm one.", "We need the red one."),
    Example("We left. Um, then it rained.", "We left. Then it rained."),
    Example("I was there in 2020. Um, we left.", "I was there in 2020. We left."),
    Example("It is ready, um.", "It is ready."),
    Example("Is it ready, uh?", "Is it ready?"),
    Example("I think — um — we should go.", "I think — we should go."),
    Example("Um... okay.", "Okay."),
    Example("Uh huh uh— yes.", "Uh huh— yes."),
    Example("First line.\num, second line.", "First line.\nSecond line."),
    // The remaining comma keeps the meaning.
    Example("Let's eat, um, Grandma.", "Let's eat, Grandma."),
    Example("Eggs, um, milk, and bread.", "Eggs, milk, and bread."),
    Example("Hold on, um, let me check.", "Hold on, let me check."),
    Example("If you want to, um, we'll go.", "If you want to, we'll go."),
    // Here the comma only marked the pause.
    Example("The results were, um, good.", "The results were good."),
    Example("Send it to, um, uh, Sam.", "Send it to Sam."),
    Example("It is in, um, the garden.", "It is in the garden."),
]

private let wordsThatOnlyLookLikeHesitations = [
    "The umbrella is on the album.",
    "Uh-huh, that works. Uh-oh.",
    "Uh huh, that works.",
    "Uh uh, don't touch that.",
    "She teaches at UM and UH.",
    "Ask Mr. Um about it.",
    "Use a 5 um filter.",
    "Stop saying um so often.",
    "It removes um and uh.",
    "He wrote \"um\" twice.",
    "Uh?",
].map(Example.init(unchanged:))

private let meaningfulFillers = [
    "So, you know, it was like, well, fine.",
    "Meet on Tuesday, no, I mean Wednesday.",
].map(Example.init(unchanged:))

private let spacingAndPunctuation = [
    Example("  Hello   there ,  world !  ", "Hello there, world!"),
    Example("Hello,, there.. Is it on?? Yes,.", "Hello, there. Is it on? Yes."),
    Example(unchanged: "Wait... what?! Well… okay."),
    Example(unchanged: "Then run git add . and commit."),
    Example(unchanged: "First line.\n\nSecond line."),
]

private let capitals = [
    Example("it works. does it? yes! good.", "It works. Does it? Yes! Good."),
    Example("\"hello there,\" she said.", "\"Hello there,\" she said."),
    Example(unchanged: "iPhone sales rose. eBay did too. npm broke."),
    Example(unchanged: "foo.bar() returns 3.14 and example.com/a.b loads notes.txt today."),
    Example(unchanged: "Bring fruit, e.g. apples, to Dr. van Dyk vs. the others."),
    Example(unchanged: "\"Stop!\" he said."),
    Example(unchanged: "Wait... and see."),
]

private let finalFullStops = [
    Example("It rained. We went home early", "It rained. We went home early."),
    Example("Um\nit rained. We went home early", "It rained. We went home early."),
    // Replies, search terms and titles.
    Example(unchanged: "Sounds good"),
    Example(unchanged: "Best pizza near Central Park New York"),
    Example(unchanged: "Sounds good. Thanks"),
    // Questions, unfinished sentences, and endings a full stop would alter.
    Example(unchanged: "It rained. So what time is it"),
    Example(unchanged: "It rained. You are still coming, right"),
    Example(unchanged: "It rained. We went to the"),
    Example(unchanged: "It broke. Please have a look at example.com"),
]

private let nothingButHesitation = [
    Example("", ""),
    Example(" \n ", ""),
    Example(unchanged: "um"),
    Example(unchanged: "Um, uh..."),
]

private let allExamples =
    hesitations + wordsThatOnlyLookLikeHesitations + meaningfulFillers
    + spacingAndPunctuation + capitals + finalFullStops + nothingButHesitation

@Test("Cleans as expected", arguments: allExamples)
func cleans(_ example: Example) {
    #expect(TranscriptCleaner.clean(example.input) == example.expected)
    #expect(TranscriptCleaner.clean(example.expected) == example.expected)
}

private let awkwardFragments = [
    "um", "Um,", "uh.", "Uh?", "and", "say", "the,", "home.", "5", "—", ",", "\n",
]

/// Rules can undo or trigger each other in odd combinations, so this tries every
/// sequence of four awkward fragments instead of a few chosen sentences.
@Test("Cleaning twice changes nothing more", arguments: awkwardFragments)
func cleaningTwiceIsStable(startingWith first: String) {
    var unstable: [String] = []
    for second in awkwardFragments {
        for third in awkwardFragments {
            for fourth in awkwardFragments {
                let input = [first, second, third, fourth].joined(separator: " ")
                let once = TranscriptCleaner.clean(input)
                if TranscriptCleaner.clean(once) != once { unstable.append(input) }
            }
        }
    }
    #expect(unstable.isEmpty)
}

#if DEBUG
    private let isOptimisedBuild = false
#else
    private let isOptimisedBuild = true
#endif

/// Cleanup shares a 500 ms budget with transcription, so it must cost almost
/// nothing. Only the optimised build is timed, because that is what people run.
/// The fastest of several runs is used, so a busy machine is unlikely to fail it.
@Test("Cleans 100 words in under 5 ms", .enabled(if: isOptimisedBuild, "Needs -c release"))
func isFast() {
    let text = String(repeating: "Um, we went home, uh, early and it rained. ", count: 12)
    let clock = ContinuousClock()
    let fastest = (0..<20).map { _ in
        clock.measure { _ = TranscriptCleaner.clean(text) }
    }.min()!
    #expect(fastest < .milliseconds(5))
}
