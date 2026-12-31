import CadenceFormatting
import Testing

/// Every sentence starts with a capital.
private let capitals = [
    Example("it rained. we stayed home.", "It rained. We stayed home."),
    Example("one more thing. is it ready?", "One more thing. Is it ready?"),
    Example("first line.\nsecond line.", "First line.\nSecond line."),
    Example("hello. new paragraph. goodbye.", "Hello.\n\nGoodbye."),
    // A pause that broke a line in the middle of a sentence is not a break.
    Example(
        "closing line for the newsletter\nAs always, if you have a story idea",
        "Closing line for the newsletter as always, if you have a story idea"),
    Example("we went to\nParis last year.", "We went to Paris last year."),
    Example("we drove to\nSpringfield last year.", "We drove to Springfield last year."),
    Example("we went to\nthe park.", "We went to the park."),
    Example("first line.\n\nSecond line.", "First line.\n\nSecond line."),
]

/// Punctuation that earlier sentences and questions already carry is not
/// changed, and a name keeps its capital however a broken line left it.
private let unchangedShape = [
    Example.unchanged("It rained. We went home early."),
    Example.unchanged("Is it ready? Yes! Good."),
    Example.unchanged("iPhone sales rose. eBay did too."),
    Example.unchanged("\"Stop!\" he said."),
]

/// A final full stop is added only when the text is clearly prose.
private let fullStops = [
    Example("It rained. We went home early", "It rained. We went home early."),
    Example("One thing. We counted twenty seven people", "One thing. We counted 27 people."),
    Example("One thing. It cost about fifteen dollars", "One thing. It cost about $15."),
]

/// A lone phrase may be a search term, a title or a chat reply, and a question
/// or an unfinished sentence must not be given a full stop.
private let noFullStops = [
    Example.unchanged("Sounds good"),
    Example.unchanged("Best pizza near Central Park New York"),
    Example.unchanged("It rained. So what time is it"),
    Example.unchanged("It rained. We went to"),
    Example.unchanged("It rained. You are still coming, right"),
    Example.unchanged("It rained. Please have a look at example.com"),
]

@Test("Capitalises each sentence", arguments: capitals)
func capitalisesSentences(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Leaves text that is already right alone", arguments: unchangedShape)
func leavesShapedTextAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Adds the final full stop", arguments: fullStops)
func addsFullStop(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Leaves a phrase without a full stop", arguments: noFullStops)
func leavesPhraseAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Formats empty text as empty")
func formatsEmpty() {
    #expect(TranscriptFormatter.format("") == "")
    #expect(TranscriptFormatter.format("  \n ") == "")
}
