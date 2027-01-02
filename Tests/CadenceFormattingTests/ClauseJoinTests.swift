import Testing

@testable import CadenceFormatting

struct ClauseJoinTests {
    private func finished(_ before: String, _ next: String) -> String? {
        TranscriptFormatter.joinClauses(before, next).map {
            TranscriptFormatter.format(TranscriptFormatter.joinSegments($0))
        }
    }

    @Test func wholeSentencesAreJoinedUnchanged() {
        #expect(finished("We leave at noon.", "Bring a coat.") == "We leave at noon. Bring a coat.")
        #expect(finished("Is it open?", "I hope it is.") == "Is it open? I hope it is.")
        #expect(finished("She came first.", "He was late.") == "She came first. He was late.")
    }

    /// Joined, each of these would say something else than the same words in one piece.
    @Test(arguments: [
        ("It costs four thousand.", "Three hundred dollars."),
        ("It costs 4,000.", "Dollars in total."),
        ("It grew by a lot.", "5 percent in May."),
        ("We need seven chairs.", "Wait, no, four chairs."),
        ("Call the office.", "Scratch that, call home."),
        ("Meet me on Tuesday.", "Actually, make that Thursday."),
        ("I need two things. Number.", "One, milk."),
        ("I need three things. First.", "Milk."),
        ("I put it on the.", "Table in the hall."),
        ("I put it on the", "Table in the hall."),
        ("We went to the shop.", "and bought milk."),
        ("We went to the shop.", "And bought milk."),
        ("I wonder...", "Is it open?"),
        ("Bring the red,", "The blue and the green."),
        ("He said that is fine.", "Fine by me."),
        ("", "Bring a coat."), ("Bring a coat.", ""),
    ])
    func whatMaySpanThePauseIsHeardInOnePiece(before: String, next: String) {
        #expect(finished(before, next) == nil)
    }

    @Test func aListSpokenWithPausesIsStillAList() {
        let clauses = ["I need two things.", "Number one, milk.", "Number two, eggs."]
        let whole = TranscriptFormatter.format(clauses.joined(separator: " "))
        let first = TranscriptFormatter.joinClauses(clauses[0], clauses[1])
        #expect(first.flatMap { finished($0, clauses[2]) } == whole)
        #expect(whole.contains("\n2. Eggs"))
    }
}
