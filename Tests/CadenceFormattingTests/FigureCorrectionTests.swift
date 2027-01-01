import CadenceFormatting
import Testing

private let corrected = [
    // The new figure takes the place of the old one.
    Example("Raise it from 30 to 40, no 45, and save.", "Raise it from 30 to 45, and save."),
    Example("Doors open at 7, sorry, doors open at 8.", "Doors open at 8."),
    Example("It starts at 7, sorry, starts at 8, by the gate.", "It starts at 8, by the gate."),
    Example("It broke in version 2.6. Wait, no, 2.7 when we moved.", "It broke in version 2.7 when we moved."),
    Example("It is due May 3rd, sorry, May 9th.", "It is due May 9th."),
    Example("We sold 1,200 tickets. Sorry, no. 1,100 tickets, in the end.", "We sold 1,100 tickets, in the end."),
    Example("It cost $15, sorry, $20.", "It cost $20."),
    // A unit that was not taken back stays.
    Example("Come at 9 AM. Sorry, 9.30. The door is open.", "Come at 9:30 AM. The door is open."),
    Example("Cut 12 boards, sorry, 14.", "Cut 14 boards."),
    // Days.
    Example("Are you free Monday? No wait, Tuesday?", "Are you free Tuesday?"),
    Example("I'll call tonight. I mean tomorrow morning, before work.", "I'll call tomorrow morning, before work."),
    Example("Do you want 10? No wait, 20.", "Do you want 20?"),
    // "Make that" changes the figure and keeps the rest.
    Example("Order 10 pizzas. Make that 12.", "Order 12 pizzas."),
    Example("Wait 30 seconds. Actually make it 40. Then retry.", "Wait 40 seconds. Then retry."),
    Example("Allow 20 calls an hour. Make that 15 per person.", "Allow 15 calls an hour per person."),
]

private let leftAlone = [
    // Explaining, answering and reporting are not correcting.
    Example.unchanged("Not today, I mean tomorrow."),
    Example.unchanged("It isn't 15, sorry, 16."),
    Example.unchanged("Is it 15? No, 16."),
    Example.unchanged("Did we sell 1,200 tickets? Sorry, no. 1,100 tickets."),
    Example.unchanged("The limit is 10 calls. Make that 20."),
    Example.unchanged("The font is 12 points. Make it 14."),
    Example.unchanged("There's no 10, no 12."),
    Example.unchanged("Yes to 10, no to 5."),
    Example.unchanged("I have 10, no 5, no 6."),
    Example.unchanged("I said 15, I mean 15!"),
    Example.unchanged("He ran 5 miles. I mean 5, wow."),
    Example.unchanged("He ran 5 miles. I mean five, wow."),
    Example.unchanged("She scored 20 points, sorry, 20."),
    // The cue begins an ordinary sentence.
    Example.unchanged("We close at 15. Sorry, 16 people are still waiting."),
    Example.unchanged("There are 12, no two are alike."),
    Example.unchanged("The score was 12, no one else came close."),
    Example.unchanged("See you Monday. Sorry I missed you."),
    Example.unchanged("She played Opus 27, no 2, and left."),
    // The two sides do not match, so it is not clear what is replaced.
    Example.unchanged("It cost $15, no 20."),
    Example.unchanged("Wait 10 minutes. Make that 5 hours."),
    Example.unchanged("Move 10 chairs to room 12 today. Make that 14."),
    Example.unchanged("Meet in room 12, sorry, on floor 14."),
]

@Test("Swaps a figure or day corrected out loud", arguments: corrected)
func swapsCorrectedFigures(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Keeps figures that were not corrected", arguments: leftAlone)
func keepsOtherFigures(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("A figure correction does not cross a line break")
func staysOnItsLine() {
    let text = "Bring 12.\n\nSorry, 14."
    #expect(TranscriptFormatter.format(text) == text)
}
