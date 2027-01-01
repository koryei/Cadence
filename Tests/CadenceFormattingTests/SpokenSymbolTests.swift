import CadenceFormatting
import Testing

private let conversions = [
    // Decimals and versions.
    Example("The rate is two point five percent.", "The rate is 2.5%."),
    Example("Two point five million people live there.", "2.5 million people live there."),
    Example("We raised one point two million dollars.", "We raised $1.2 million."),
    Example("The score was three point one four.", "The score was 3.14."),
    Example("Install version two point three point one today.", "Install version 2.3.1 today."),
    Example("It needs macOS fifteen point four.", "It needs macOS 15.4."),
    Example("The cable is 2 point 5 metres.", "The cable is 2.5 metres."),
    // Ordinals.
    Example("That was the twenty first century.", "That was the 21st century."),
    Example("Her office is on the fifteenth floor.", "Her office is on the 15th floor."),
    Example("It is their forty second anniversary.", "It is their 42nd anniversary."),
    Example("Come on the twentieth of June.", "Come on the 20th of June."),
    // Years and times.
    Example("She moved here in nineteen ninety nine.", "She moved here in 1999."),
    Example("It opens in March twenty twenty eight.", "It opens in March 2028."),
    Example("Due June fifth twenty twenty seven.", "Due June 5, 2027."),
    Example("The bus leaves at four oh five PM.", "The bus leaves at 4:05 PM."),
    Example("The bus leaves at 4 45 PM.", "The bus leaves at 4:45 PM."),
    // Phone numbers and codes.
    Example("My phone is five five five oh one four two.", "My phone is 555-0142."),
    Example(
        "Call two one two five five five oh one nine eight.", "Call 212-555-0198."),
    Example("The code is eight three oh six.", "The code is 8306."),
    // Measurements.
    Example("The file is five gigabytes.", "The file is 5 gigabytes."),
    Example("We ran three kilometres.", "We ran 3 kilometres."),
    // Money the engine half wrote.
    Example("They spent 5 million dollars.", "They spent $5 million."),
    Example("Lunch was 12 dollars and 5 cents.", "Lunch was $12.05."),
    // Addresses.
    Example("The website is example dot com.", "The website is example.com."),
    Example("Go to example dot com for more.", "Go to example.com for more."),
    Example("Visit example dot org slash help.", "Visit example.org/help."),
    Example("Email me at sam at example dot com.", "Email me at sam@example.com."),
    Example("My email is jo dot park at example dot com.", "My email is jo.park@example.com."),
]

/// Each of these could mean something else, or is ordinary speech.
private let leftAsHeard = [
    "At one point two people left.",
    "I agree up to a point, five of us did.",
    "Two point five is what I got.",
    "Look at point two point five.",
    "We have three point one is cost.",
    "It was nine point twenty five.",
    "The twentieth time was lucky.",
    "He came in twenty first.",
    "They booked twenty first class seats.",
    "It was the eleventh hour.",
    "On the fifth floor.",
    "Nineteen eighty four was a good year.",
    "We split them in twenty fifteen minute blocks.",
    "One two three four is a bad code.",
    "Read out five five five oh one four two.",
    "The code is four oh seven twelve.",
    "Call me when nine one one one of them rings.",
    "A hundred and one kilobytes of doubt.",
    "One kilometre is enough.",
    "The dot com boom was loud.",
    "Put a dot com at the end.",
    "I sent an email about dot com stocks.",
    "The site went dot com early.",
    "She drew a dot net on the page.",
    "Connect each dot to the next.",
    "That is 1 point 2 of them missed.",
    "It costs 5 to 10 million dollars.",
    "Row 3 30 people sat down.",
]

@Test("Writes spoken numbers and symbols as typed", arguments: conversions)
func writesSymbols(_ example: Example) {
    let written = TranscriptFormatter.format(example.input)
    #expect(written == example.expected)
    #expect(TranscriptFormatter.format(written) == written)
}

@Test("Leaves ambiguous phrases as heard", arguments: leftAsHeard)
func leavesAmbiguousPhrases(_ text: String) {
    #expect(TranscriptFormatter.format(text) == text)
}
