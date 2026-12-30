import Testing

@testable import CadenceMac

struct ScreenTermTests {
    private func spellings(_ text: String) -> [String] {
        TermRules.terms(in: text, source: .nearbyText).map(\.spelling)
    }

    @Test func namesArePickedOutOfProse() {
        #expect(
            spellings("Siobhan\nThe meeting with Koryei is about GitHub. We use whisper.blood.")
                == ["Siobhan", "Koryei", "GitHub", "whisper.blood"])
    }

    @Test func keysAndCodesAreLeftOut() {
        #expect(spellings("NotARealKeyButJustAsLongAsOneWouldBe").isEmpty)
        #expect(spellings("X1234567").isEmpty)
    }

    @Test func documentsGiveFoldersButNeverAWebAddressQuery() {
        #expect(
            TermRules.terms(inDocument: "file:///Users/sam/Projects/cadence/My%20notes.txt")
                .map(\.spelling) == ["cadence", "Projects", "sam"])
        #expect(
            TermRules.terms(inDocument: "https://example.com/koryei/flick?token=Secret")
                .map(\.spelling) == ["flick", "koryei"])
    }

    @Test func ordinaryAppNamesAreMarkedAsUnsure() {
        let terms = TermRules.terms(forApplications: ["Notes.app", "TextEdit.app", ".localized"])
        #expect(terms.map(\.spelling) == ["Notes", "TextEdit"])
        #expect(terms.map(\.isDistinctive) == [false, true])
    }

    private struct Matcher: TermMatcher {
        let answer: @Sendable (String, [ScreenTerm]) -> String
        func respell(_ transcript: String, using terms: [ScreenTerm]) -> String {
            answer(transcript, terms)
        }
    }

    /// Terms that arrive too late must not be kept anywhere.
    @Test func theMatcherGetsWhatArrivedInTime() {
        let collector = TermCollector()
        let matcher = Matcher { text, terms in text + terms.map(\.spelling).joined() }
        let cleanUp = matcher.cleanUp(using: collector) { "<\($0)>" }
        collector.add([ScreenTerm(spelling: "Whop", source: .windowTitle, isDistinctive: false)])
        #expect(cleanUp("a ") == "<a Whop>")
        collector.add([ScreenTerm(spelling: "Late", source: .windowTitle, isDistinctive: false)])
        #expect(cleanUp("a ") == "<a >")
    }

    @Test func aMatcherCannotLoseTheWords() {
        let cleanUp = Matcher { _, _ in " " }.cleanUp(using: TermCollector()) { $0 }
        #expect(cleanUp("every word") == "every word")
    }
}
