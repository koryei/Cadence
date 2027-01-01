import CadenceFormatting
import Testing

private let money = [
    Example("thirty five dollars", "$35"),
    Example("twelve euros", "€12"),
    Example("five dollars", "$5"),
    Example("five hundred dollars.", "$500."),
    Example("She paid twenty dollars.", "She paid $20."),
    Example("She paid twenty euros and left.", "She paid €20 and left."),
    Example("Seven hundred yen is about four dollars.", "¥700 is about $4."),
    Example("five dollars and fifty cents", "$5.50"),
    Example("twelve dollars and five cents.", "$12.05."),
    Example("twelve euros and fifty cents", "€12.50"),
]

/// "pounds" is a weight far more often than it is money, so it never becomes a
/// money symbol. The number in front of it is still a number, and still becomes
/// a figure.
private let weights = [
    Example.unchanged("I lost five pounds."),
    Example("The bag weighs twenty five pounds.", "The bag weighs 25 pounds."),
    Example.unchanged("He earned a handful of cents."),
    Example.unchanged("Dollars and sense are different things."),
]

private let percentages = [
    Example("fifteen percent", "15%"),
    Example("Two point five percent is enough.", "2.5% is enough."),
    Example("five percent", "5%"),
    Example("fifteen per cent", "15%"),
    Example("It went up a hundred percent.", "It went up 100%."),
    Example("The rate is fifty percent of the total.", "The rate is 50% of the total."),
    Example("Sales rose one thousand percent.", "Sales rose 1,000%."),
]

/// "percent" is not a unit when no number is in front of it, and a decimal
/// percentage is left whole.
private let notPercentages = [
    Example.unchanged("Half a percent of people agreed."),
    Example.unchanged("A certain percent will always complain."),
]

@Test("Writes money as figures", arguments: money)
func writesMoney(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Never reads a weight as money", arguments: weights)
func leavesWeightsAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Writes percentages as figures", arguments: percentages)
func writesPercentages(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Leaves percentages that are not percentages alone", arguments: notPercentages)
func leavesOrdinaryPercentAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}
