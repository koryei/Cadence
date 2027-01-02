extension TranscriptFormatter {
    // A dictation may be transcribed clause by clause, cut in the pauses. The speech model
    // then hears less of the sentence. Where that could change the text, these two say so,
    // and the sound on both sides of the cut is transcribed again in one piece. They are
    // strict on purpose: a wrong "no" costs a little time, a wrong "yes" costs words.

    /// Whether the text may be the end of a clause. Not after "the", a number or a comma,
    /// where the next words clearly belong to the same thought.
    public static func mayEndClause(_ text: String) -> Bool {
        let words = Fragment.split(text).filter(\.hasLetterOrNumber)
        guard let last = words.last, let mark = text.last(where: { !$0.isWhitespace }),
            ".?!".contains(mark), !text.hasSuffix("..")
        else { return false }
        // "First. [pause] Milk." counts, and "that was the first." does not.
        let isAlone = words.dropLast().last?.endsSentence ?? true
        return !isNumber(last) && last.key != "number"
            && !(isAlone && opensAList.contains(last.key))
            && !FormatterVocabulary.unfinishedEndings.contains(last.key)
    }

    /// The texts of two clauses as one, or nil if something may span the pause between them.
    public static func joinClauses(_ before: String, _ next: String) -> String? {
        let start = Fragment.split(next).filter(\.hasLetterOrNumber).prefix(3)
        guard mayEndClause(before), let first = start.first,
            let last = Fragment.split(before).last(where: \.hasLetterOrNumber),
            // The model writes a small letter when it hears the middle of a sentence.
            first.stem.first?.isLowercase != true,
            !isNumber(first), !continuesANumber.contains(first.key),
            // Said twice, or heard twice?
            first.key != last.key,
            !FormatterVocabulary.neverOpensAClause.contains(first.key),
            // "Seven thousand. [pause] Wait, no, four thousand." takes back what came before.
            !corrections.contains(where: { start.map(\.key).starts(with: $0) })
        else { return nil }
        return before + "\n" + next
    }

    private static func isNumber(_ word: Fragment) -> Bool {
        word.isNumberWord || word.stem.contains(where: \.isNumber)
    }

    private static let opensAList: Set = ["first", "second", "third", "finally"]

    private static let continuesANumber: Set = [
        "point", "percent", "dollars", "dollar", "euros", "pounds", "cents", "hundred",
        "thousand", "million", "billion", "am", "pm", "a.m", "p.m", "o'clock", "dot", "at",
    ]

    private static let corrections = [
        ["wait"], ["no"], ["sorry"], ["scratch", "that"], ["i", "mean"], ["i", "meant"],
        ["actually"], ["make", "that"], ["or", "rather"],
    ]
}

extension FormatterVocabulary {
    /// After these, the full stop in front was most likely only the pause.
    static let neverOpensAClause: Set<String> = [
        "and", "or", "but", "because", "which", "who", "whose", "than", "of", "to", "with",
        "from", "for", "by", "so", "that", "as",
    ]
}
