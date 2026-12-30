import CadenceFormatting
import Testing

/// A correction replaces what it corrects and leaves no trace of itself.
private let corrections = [
    Example("seven thousand, wait no, four thousand", "4,000"),
    Example("I'll take seven thousand, wait no, four thousand.", "I'll take 4,000."),
    Example("Send it to Bob, wait no, Alice.", "Send it to Alice."),
    Example("Meet on Tuesday, no, I mean Wednesday.", "Meet on Wednesday."),
    Example("It leaves at nine, no wait, ten", "It leaves at 10"),
    Example("Send it to Bob Smith, wait no, Alice.", "Send it to Alice."),
    Example("We meet at the front, wait no, at the back.", "We meet at the back."),
    Example("Buy milk, scratch that, buy eggs.", "Buy eggs."),
    Example("Call him at five, sorry, I meant six.", "Call him at six."),
    Example("It costs fifteen dollars, wait no, fifty dollars.", "It costs $50."),
    Example("The red car, wait no, the blue car.", "The blue car."),
    Example("I'll take the red one, wait no, the blue one.", "I'll take the blue one."),
    Example("Wait no, four thousand.", "Wait no, 4,000."),
    Example.unchanged("It costs 7,000, wait no."),
    Example("It rained. Send it to Bob, wait no, Alice.", "It rained. Send it to Alice."),
]

/// The cues are also ordinary English. Where the same words mean insisting or
/// explaining rather than correcting, nothing is touched.
private let notCorrections = [
    Example.unchanged("No, I mean it, I really do."),
    Example.unchanged("I don't know, no, I mean, it's complicated."),
    Example.unchanged("There is no waiting room here."),
    Example.unchanged("We waited no more than a minute."),
    Example.unchanged("Scratch that itch for me."),
    Example.unchanged("You should, wait no, the other one."),
    // Each of these once lost words.
    Example.unchanged("There's no wait at the desk."),
    Example.unchanged("I can't wait, no matter what."),
    Example.unchanged("He left. Wait, no one told me."),
    Example.unchanged("No, wait, I'll come with you."),
    Example.unchanged("Leave at noon, wait no, let me check first."),
    Example.unchanged("The man in the red car, wait no, the woman."),
    Example.unchanged("Next time I mean to call you first."),
]

@Test("Applies corrections said out loud", arguments: corrections)
func appliesCorrections(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Leaves the same words alone when they are not corrections", arguments: notCorrections)
func leavesOrdinaryCuesAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}
