import CadenceFormatting
import Testing

private let dates = [
    Example("March fifth", "March 5"),
    Example("January twenty first", "January 21"),
    Example("December thirty first.", "December 31."),
    Example("March the fifth", "March 5"),
    Example("The meeting is May fifth.", "The meeting is May 5."),
    Example("It moved to September twenty second.", "It moved to September 22."),
    Example("March fifth at three thirty PM", "March 5 at 3:30 PM"),
]

/// Months double as ordinary words, so only a capital makes a date: "we may
/// first try" is not the first of May.
private let notDates = [
    Example.unchanged("We may first try the other one."),
    Example.unchanged("We march first thing tomorrow."),
    Example.unchanged("It was an august body of people."),
    Example.unchanged("The fifth of March works for me."),
    Example.unchanged("March thirty second is not a day."),
]

private let times = [
    Example("three thirty PM", "3:30 PM"),
    Example("twelve fifteen pm", "12:15 PM"),
    Example("three PM", "3 PM"),
    Example("She arrives at three thirty p.m.", "She arrives at 3:30 PM."),
    Example("Call me at three p.m. on Friday.", "Call me at 3 PM on Friday."),
    Example("The nine a.m. train was late.", "The 9 AM train was late."),
    Example("We met at three p.m. Then we left.", "We met at 3 PM. Then we left."),
    Example("The call is at nine ten AM.", "The call is at 9:10 AM."),
]

/// Without "AM" or "PM" a time cannot be told from a quantity, so nothing here
/// is changed.
private let notTimes = [
    Example.unchanged("Three thirty is fine by me."),
    Example.unchanged("We met at three thirty."),
    Example.unchanged("Nine o'clock works."),
    Example.unchanged("Three five PM is not a time we say."),
    // The time rule does not fire, but the number is still a number.
    Example("Twenty three PM is not an hour.", "Twenty three PM is not an hour."),
    Example.unchanged("Call me at ten oh five."),
    Example.unchanged("The meeting is at 3:30 PM."),
]

@Test("Writes dates as figures", arguments: dates)
func writesDates(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Leaves months that are ordinary words alone", arguments: notDates)
func leavesOrdinaryMonthsAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Writes times as figures", arguments: times)
func writesTimes(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Leaves a time without a suffix alone", arguments: notTimes)
func leavesUnmarkedTimesAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}
