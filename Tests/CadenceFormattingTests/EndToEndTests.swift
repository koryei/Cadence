import CadenceFormatting
import Testing

/// Whole dictations, where several rules fire on one piece of text. These are
/// the shape of a real message to a colleague, not a list of single rules.
private let dictations = [
    Example(
        "Hey Sam, comma, thanks for the update. We raised thirty five thousand dollars, "
            + "wait no, thirty two thousand dollars on March fifth at three thirty PM. "
            + "New paragraph. See you soon.",
        "Hey Sam, thanks for the update. We raised $32,000 on March 5 at 3:30 PM.\n\n"
            + "See you soon."),
    Example(
        "the the invoice came to four thousand three hundred dollars, sorry, I meant "
            + "three thousand two hundred dollars. It is due on September twenty second",
        "The invoice came to $3,200. "
            + "It is due on September 22."),
    Example(
        "did you send the contract to Bob, wait no, Alice, question mark",
        "Did you send the contract to Alice?"),
    Example(
        "Here is the plan, bullet point, call Miguel on Monday. Bullet point, send the "
            + "invoice. bullet point, book the room",
        "Here is the plan:\n- Call Miguel on Monday.\n- Send the invoice.\n- Book the room"),
]

@Test("Formats whole dictations", arguments: dictations)
func formatsWholeDictations(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

/// The engine takes words away on purpose: a command becomes a mark, a cue
/// withdraws what it corrects, a stutter loses its second copy. It must never
/// take away the dictation itself, so text with words in it always comes back
/// with words in it. Principle 1 of the project outranks every rule here.
@Test(
    "Never loses the dictation",
    arguments: [
        "Scratch that", "Scratch that.", "Wait no", "wait no, wait no", "no, I mean",
        "um", "Um, uh...", "Stop, period",
        "Wait no, four thousand", "four thousand, wait no",
    ])
func neverLosesTheDictation(_ input: String) {
    let formatted = TranscriptFormatter.format(input)
    // A figure has no letters, and "four thousand" becoming "4,000" is right.
    #expect(
        formatted.contains { $0.isLetter || $0.isNumber },
        "formatted to \(formatted.debugDescription)")
}
