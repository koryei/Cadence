import CadenceFormatting
import Testing

/// A command that was clearly set apart becomes the mark it names, and the
/// words themselves disappear.
private let marks = [
    Example("Are you coming, question mark", "Are you coming?"),
    Example("Hello, period, goodbye", "Hello. Goodbye"),
    Example("Add milk, comma, eggs, and bread.", "Add milk, eggs, and bread."),
    Example.unchanged("The liver, colon, lungs."),
    Example("Wait, comma, what?", "Wait, what?"),
    Example("I said stop, period.", "I said stop."),
]

private let breaks = [
    Example("First line. new paragraph. Second line.", "First line.\n\nSecond line."),
    Example("First line. new line. Second line.", "First line.\nSecond line."),
    Example("Dear Sam, new paragraph, thanks for your help.", "Dear Sam,\n\nThanks for your help."),
]

private let bullets = [
    Example("Here are the items, bullet point, milk", "Here are the items:\n- Milk"),
    Example(
        "Shopping, bullet point, milk, bullet point, eggs",
        "Shopping:\n- Milk\n- Eggs"),
]

/// The words are ordinary English far more often than they are commands. With
/// nothing setting the command apart, the text is left alone.
private let notCommands = [
    // A break needs a pause on both sides.
    Example.unchanged("Start a new paragraph after this one."),
    Example.unchanged("We opened it, new line and all."),
    Example.unchanged("New paragraph styles are nice."),
    Example.unchanged("The Jurassic period was long."),
    Example.unchanged("It happened in that period."),
    Example.unchanged("We launched a new line of products."),
    Example.unchanged("Add a bullet point to the slide."),
    Example.unchanged("Please use a colon here."),
    Example.unchanged("Hello period"),
    Example.unchanged("This is the new normal."),
]

@Test("Writes spoken marks", arguments: marks)
func writesMarks(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Breaks lines and paragraphs", arguments: breaks)
func writesBreaks(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Writes bullet points", arguments: bullets)
func writesBullets(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Leaves ordinary words that look like commands alone", arguments: notCommands)
func leavesOrdinaryCommandWordsAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}
