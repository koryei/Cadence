/// Gives the text the shape of written sentences.
///
/// Each sentence starts with a capital, and a dictation that is clearly prose
/// ends with a full stop. Nothing is ever lowercased: a capital in the wrong
/// place is a blemish, while a name written small is a mistake the person has
/// to notice and fix.
enum SentenceShape {
    static func apply(_ fragments: inout [Fragment]) {
        capitalise(in: &fragments)
        addFinalFullStop(to: &fragments)
    }

    // MARK: - Capitals

    private static func capitalise(in fragments: inout [Fragment]) {
        for index in fragments.indices
        where startsSentence(at: index, in: fragments) {
            fragments[index].capitalise()
        }
    }

    private static func startsSentence(at index: Int, in fragments: [Fragment]) -> Bool {
        guard index > 0 else { return true }
        let previous = fragments[index - 1]
        if previous.endsSentence { return true }
        // A paragraph always starts a sentence, however the one before it ended.
        if fragments[index].spacing == .paragraph { return true }
        // A bullet begins a line of its own, even when a colon introduced it.
        return previous.isListNumber || (previous.isBulletMarker && previous.spacing != .space)
    }

    // MARK: - The final full stop

    /// Adds a full stop only when earlier punctuation shows this is prose, and
    /// the last sentence looks like a complete statement. A lone phrase may be
    /// a search term, a title or a chat reply, where a full stop would be
    /// wrong.
    ///
    /// - Parameter evenAfterOneSentence: the text is known to be prose.
    static func addFinalFullStop(
        to fragments: inout [Fragment], evenAfterOneSentence: Bool = false
    ) {
        let previousEnd = fragments.dropLast().lastIndex(where: \.endsSentence)
        guard let last = fragments.last, previousEnd != nil || evenAfterOneSentence else { return }

        let sentence = fragments[(previousEnd.map { $0 + 1 } ?? 0)...]
        // A list item does not take a full stop at the end of the list.
        if sentence.contains(where: { $0.isBulletMarker || $0.isListNumber }) { return }
        let fewestWords = 4
        guard sentence.count >= fewestWords,
            sentence.allSatisfy({ $0.isDash || $0.isPlainWord || $0.isFigure }),
            let ending = last.text.last,
            ending.isLetter || ending.isNumber || ending == "%",
            !FormatterVocabulary.unfinishedEndings.contains(last.key),
            !FormatterVocabulary.questionEndings.contains(last.key)
        else { return }

        // "And what time is it" is a question even without its question mark.
        let opening = sentence.lazy
            .map(\.key)
            .first { !FormatterVocabulary.sentenceLeadIns.contains($0) }
        if let opening, FormatterVocabulary.questionOpenings.contains(opening) { return }

        fragments[fragments.count - 1].text += "."
    }
}
