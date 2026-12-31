import Testing

@testable import CadenceFormatting

struct PhraseJoinTests {
    /// Types phrases the way a session does.
    private func typed(_ phrases: [String], _ style: WritingStyle = .plain) -> String {
        phrases.reduce("") { before, phrase in
            before
                + TranscriptFormatter.phrase(
                    TranscriptFormatter.format(phrase, style: style), from: phrase, after: before,
                    style: style)
        }
    }

    @Test(arguments: [
        (["I think we", "The budget is fine."], "I think we the budget is fine."),
        (["I think we", "Sarah and I agree."], "I think we Sarah and I agree."),
        (["we met in", "austin last week."], "We met in austin last week."),
        (["It works.", "the rest can wait."], "It works. The rest can wait."),
        // The rules for whole texts would end the second phrase with a full stop.
        (["It works. And I think that we need", "more time."], "It works. And I think that we need more time."),
    ])
    func sentencesRunOnAcrossPhrases(phrases: [String], expected: String) {
        #expect(typed(phrases) == expected)
    }

    /// Too late to take back, so everything that was said stays.
    @Test func aCorrectionInALaterPhraseIsWrittenOut() {
        #expect(
            typed(["We need seven thousand,", "wait no, four thousand."])
                == "We need 7,000, wait no, 4,000.")
    }

    @Test func aTerminalNeverGetsALineBreak() {
        let text = TranscriptFormatter.phrase(
            "echo one\necho two\n", from: "my snippet", after: "ls", style: .terminal)
        #expect(text == " echo one echo two")
    }
}
