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

private let formatting = Array(repeating: "Formatic.", count: 28).joined(separator: " ")

/// A speech model can get stuck and write the same thing over and over. Four
/// or more copies in a row become one.
private let loops = [
    Example(formatting, "Formatic."),
    Example("I said " + formatting + " Then I stopped.", "I said Formatic. Then I stopped."),
    Example("Formatting formatting formatting formatting", "Formatting"),
    Example("go home go home go home go home.", "Go home."),
    Example(
        "Send it today. Send it today. Send it today. Send it today. Thanks.",
        "Send it today. Thanks."),
    Example("no no no no", "No"),
]

/// What people repeat on purpose stays, up to three times.
private let deliberateTriples = [
    Example.unchanged("No, no, no."),
    Example.unchanged("It was very very very good."),
    Example.unchanged("Ha ha ha, that was funny."),
    Example.unchanged("New York, New York, New York."),
    Example.unchanged("Row, row, row your boat."),
    Example.unchanged("Call 5 5 5 1 2 3 4."),
]

@Test("Breaks repetition loops", arguments: loops)
func breaksLoops(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Keeps deliberate triples", arguments: deliberateTriples)
func keepsDeliberateTriples(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Collapses stutters", arguments: stutters)
func collapsesStutters(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Keeps repeats that mean something", arguments: deliberateRepeats)
func keepsDeliberateRepeats(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}
