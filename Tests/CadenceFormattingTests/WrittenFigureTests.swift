import CadenceFormatting
import Testing

/// What the speech engine writes half in figures and half in words.

private let times = [
    Example("The class starts at 8am.", "The class starts at 8 AM."),
    Example("Lunch is at 12.45pm on Friday", "Lunch is at 12:45 PM on Friday"),
    Example("Doors open 5:30PM, not before.", "Doors open 5:30 PM, not before."),
    Example("Ring me around 2.15 pm.", "Ring me around 2:15 PM."),
    Example("9pm works for me", "9 PM works for me"),
]

private let notTimes = [
    // Already good writing.
    Example.unchanged("The class starts at 8 a.m. every day."),
    Example.unchanged("It is version 2.15 of the app."),
    Example.unchanged("Is level 2.10 am I right"),
    Example.unchanged("The part is labelled 40pm."),
    Example.unchanged("The shift runs 8-9am."),
]

private let money = [
    Example("The repair was 80 dollars.", "The repair was $80."),
    Example("It was 7 dollars and 25 cents.", "It was $7.25."),
    Example("They raised 12,500 euros", "They raised €12,500"),
    Example("Rent went up 4 percent this year.", "Rent went up 4% this year."),
    Example("About 2.5 per cent of them agreed.", "About 2.5% of them agreed."),
    Example("The quote came to $2400.", "The quote came to $2,400."),
    Example("We owe $13250.75 now.", "We owe $13,250.75 now."),
    Example("Set aside 2000 dollars for it.", "Set aside $2,000 for it."),
]

private let notMoney = [
    Example.unchanged("That is a lot in 1995 dollars."),
    Example.unchanged("It costs 5 to 10 dollars."),
    Example.unchanged("It was 7 euros 25."),
    Example.unchanged("I shop at the 10 Dollar Store."),
    Example.unchanged("Give me 100, percent is not what I meant."),
    Example.unchanged("The tag reads $0042."),
]

private let codes = [
    Example("My account 4 0 7 7 1 9 is locked.", "My account 407719 is locked."),
    Example("The code is 9 3 0 2.", "The code is 9302."),
    Example("Ask for ticket number 6-6-1-8 today.", "Ask for ticket number 6618 today."),
]

/// Digits that were meant one by one, or that nothing names as one code.
private let notCodes = [
    Example.unchanged("Dial 8 8 8 2 0 1 9."),
    Example.unchanged("Pick a number. 3 9 4 1 are taken."),
    Example.unchanged("The code counts 1 2 3 4."),
    Example.unchanged("Rows with number 3 4 5 are free."),
    Example.unchanged("The code is 4 0 7 12."),
    Example.unchanged("The scores by number were 7, 8, 9, 6."),
]

private let addresses = [
    Example(
        "Read example.org slash guides before Monday.",
        "Read example.org/guides before Monday."),
    Example("It is at docs.example.io slash api slash keys.", "It is at docs.example.io/api/keys."),
    Example("Please email me at lee at example.com.", "Please email me at lee@example.com."),
    Example("My email is r.ortiz at example.co.uk", "My email is r.ortiz@example.co.uk"),
    Example(
        "Her email address is kim_42 at mail.example.net.",
        "Her email address is kim_42@mail.example.net."),
]

private let notAddresses = [
    Example.unchanged("Open notes.txt slash archive for me."),
    Example.unchanged("We should slash prices this week."),
    Example.unchanged("Visit example.com slash the old pages are gone."),
    Example.unchanged("I work at example.com now."),
    Example.unchanged("The email is hosted at example.com."),
    Example.unchanged("Email me at work at example.com."),
    Example.unchanged("Send the email to the team at example.com."),
]

@Test("Tidies times the engine wrote", arguments: times)
func tidiesWrittenTimes(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Tidies money and percentages the engine wrote", arguments: money)
func tidiesWrittenMoney(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Joins a code read out digit by digit", arguments: codes)
func joinsCodes(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Writes web and email addresses", arguments: addresses)
func writesAddresses(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test(
    "Leaves what only looks like one of these",
    arguments: notTimes + notMoney + notCodes + notAddresses)
func leavesLookalikesAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test(
    "Formatting these twice changes nothing more", arguments: times + money + codes + addresses)
func writtenFiguresAreStable(_ example: Example) {
    let once = TranscriptFormatter.format(example.input)
    #expect(TranscriptFormatter.format(once) == once)
}

@Test("Code keeps figures and addresses as heard")
func codeKeepsWhatWasHeard() {
    let text = "curl example.com slash health at 9am for 5 percent"
    #expect(TranscriptFormatter.format(text, style: .terminal) == text)
}
