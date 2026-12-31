import CadenceFormatting
import Testing

struct CursorFitTests {
    @Test(arguments: [
        // Carrying on a sentence.
        ("I think", "The plan works.", " the plan works."),
        ("I think ", "The plan works.", "the plan works."),
        ("Yes, ", "But not today.", "but not today."),
        // A new sentence or line keeps its capital.
        ("Done.", "The next one.", " The next one."),
        ("Done. ", "The next one.", "The next one."),
        ("Hello Sam,\n", "The report is ready.", "The report is ready."),
        ("Two things:", "The first.", " The first."),
        // Names, "I" and capitals used on purpose are never lowercased.
        ("I asked ", "Will about it.", "Will about it."),
        ("I love ", "The Beatles.", "The Beatles."),
        ("and ", "I agree.", "I agree."),
        ("in the ", "US office.", "US office."),
        // List items.
        ("- ", "Buy milk", "Buy milk"),
        ("•", "Buy milk", " Buy milk"),
        ("Shopping\n2. ", "2. Eggs", "Eggs"),
        ("2. ", "1. Eggs", "1. Eggs"),
        ("- buy milk", "And eggs", " and eggs"),
        // Places where a space would do harm.
        ("sam@", "Example", "Example"),
        ("see https://example.com/", "Docs", "Docs"),
        ("He said \"", "Hello there", "Hello there"),
        ("(", "Or not", "Or not"),
        ("He said \"hi\"", "Then left.", " Then left."),
        ("Wait", ", really?", ", really?"),
        // Nothing known: leave it.
        ("", "The plan works.", "The plan works."),
    ])
    func fitsTheStartOfTheText(before: String, text: String, expected: String) {
        #expect(CursorFit.fit(text, after: before) == expected)
    }
}
