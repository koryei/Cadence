import CadenceFormatting
import Testing

/// A stutter or a repeated word collapses to one copy.
private let stutters = [
    Example("the the cat sat", "The cat sat"),
    Example("I I don't know", "I don't know"),
    Example("We we should go.", "We should go."),
    Example("the the the end", "The end"),
    Example("Did you, did you take the trash out already", "Did you take the trash out already"),
    Example("He is a, he is a doctor.", "He is a doctor."),
    Example("I was, I was late.", "I was late."),
]

/// Repetition that carries meaning is not a stutter. A whole sentence said
/// twice, a word repeated for emphasis, and a repeated number all keep both.
private let deliberateRepeats = [
    Example.unchanged("Call 5 5 5 1 2 3 4."),
    Example.unchanged("New York, New York is great."),
    Example.unchanged("It went over and over and over."),
    Example.unchanged("I know, I know."),
    Example.unchanged("It works. It works."),
    Example.unchanged("No, no, thank you."),
    Example.unchanged("It was very very good."),
    Example.unchanged("She had had enough."),
    Example.unchanged("The fact that that happened is odd."),
    Example.unchanged("Twenty twenty was strange."),
    Example.unchanged("Fifty fifty is not a plan."),
    Example.unchanged("Bye bye now."),
]

@Test("Collapses stutters", arguments: stutters)
func collapsesStutters(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Keeps repeats that mean something", arguments: deliberateRepeats)
func keepsDeliberateRepeats(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}
