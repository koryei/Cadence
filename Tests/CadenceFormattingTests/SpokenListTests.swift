import CadenceFormatting
import Testing

private let lists = [
    Example(
        "I need three things. Number one, milk, number two, eggs, and number three, bread.",
        "I need three things:\n1. Milk\n2. Eggs\n3. Bread"),
    Example(
        "Number 1, call Sam. Number 2, book the room. Thanks for your help.",
        "1. Call Sam.\n2. Book the room.\n\nThanks for your help."),
    Example(
        "First, open the lid. Second, press start. Third, wait a minute.",
        "1. Open the lid.\n2. Press start.\n3. Wait a minute."),
    Example(
        "Three steps. First, open the lid. Second, press start. Finally, wait a minute.",
        "Three steps:\n1. Open the lid.\n2. Press start.\n3. Wait a minute."),
    Example(
        "There are two reasons. First, it is slow, second, it is loud.",
        "There are two reasons:\n1. It is slow\n2. It is loud"),
]

/// None of these is clearly a list, so not a word may move.
private let prose = [
    Example.unchanged("First, thank you all for coming. Second, the report is late."),
    Example.unchanged("We're number one, and they are number two, by a mile."),
    Example.unchanged("Number one priority is speed. Number two is price."),
    Example.unchanged("First, second, and third place get a prize."),
    Example.unchanged("Number one, milk, number three, bread."),
    Example.unchanged("I came in first, and second, there was cake."),
    // A story, where "finally" says that it took a while.
    Example.unchanged("First, we waited. Second, we called. Finally, the bus arrived."),
    Example.unchanged("The first item is late. The second one is not."),
    Example.unchanged(
        "First, we met in May. It rained a lot. Second, we moved. Third, we married."),
]

@Test("Writes a counted list as a list", arguments: lists)
func writesLists(_ example: Example) {
    let text = TranscriptFormatter.format(example.input)
    #expect(text == example.expected)
    #expect(TranscriptFormatter.format(text) == text)
}

@Test("Leaves counting in prose alone", arguments: prose)
func leavesProseAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}
