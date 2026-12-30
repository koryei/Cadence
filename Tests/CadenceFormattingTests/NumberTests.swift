import CadenceFormatting
import Testing

/// Numbers that become figures, with thousands separators as US English writes
/// them.
private let numerals = [
    Example("twenty five", "25"),
    Example("four thousand", "4,000"),
    Example("two hundred thousand", "200,000"),
    Example("three thousand five hundred", "3,500"),
    Example("one hundred and five", "105"),
    Example("one million", "1,000,000"),
    Example("We counted sixty three people.", "We counted 63 people."),
    Example("chapter eleven", "Chapter 11"),
    Example("route sixty six.", "Route 66."),
    Example("She turned forty last week.", "She turned 40 last week."),
    Example("The parcel weighs twelve kilos.", "The parcel weighs 12 kilos."),
    Example("It rained. We counted twenty seven people", "It rained. We counted 27 people."),
    Example("We raised four thousand three hundred dollars.", "We raised $4,300."),
]

/// A numeral where a word belongs is the error this rule must not make. Each of
/// these is ordinary speech in which a number word is not a quantity, or is
/// part of a larger number that cannot be read.
private let notQuantities = [
    // Below ten, ordinary prose keeps the word.
    Example.unchanged("One of the best, I think."),
    Example.unchanged("Two or three things came up."),
    Example.unchanged("She is one of a kind."),
    Example.unchanged("Nine to five, five days a week."),
    // Ordinals are not cardinals.
    Example.unchanged("First of all, we should go."),
    Example.unchanged("The fifth of March works for me."),
    Example.unchanged("He came in twenty first."),
    // Years, codes and idioms built from two number words.
    Example.unchanged("Nineteen eighty four was a good year."),
    Example.unchanged("Twenty twenty was strange."),
    Example.unchanged("Fifty fifty is not a plan."),
    Example.unchanged("We are open twenty four seven."),
    // Decimals are left whole.
    Example.unchanged("Two point five million people live there."),
    Example.unchanged("The price is twenty five point five"),
    // Names and brands.
    Example.unchanged("She works at Five Guys."),
    Example.unchanged("The One Show starts at eight."),
]

@Test("Writes numbers as figures", arguments: numerals)
func writesNumerals(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

@Test("Leaves numbers that are not quantities alone", arguments: notQuantities)
func leavesOrdinaryWordsAlone(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}

/// Thousands separators, written the way US English does.
private let groups = [
    Example("twenty five", "25"),
    Example("one hundred and five", "105"),
    Example("four thousand", "4,000"),
    Example("three thousand five hundred", "3,500"),
    Example("two hundred thousand", "200,000"),
    Example("one million", "1,000,000"),
    Example("twelve million three hundred forty five thousand", "12,345,000"),
]

@Test("Writes thousands separators", arguments: groups)
func writesSeparators(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}
