extension TranscriptFormatter {
    /// What to type for one phrase of Live Stream Mode, after what is already there.
    ///
    /// The rules for a whole dictation treat a phrase as a text of its own: they give
    /// it a capital, and sometimes a final full stop. In the middle of a sentence both
    /// are wrong, and what was typed is never changed, so this puts them right first.
    ///
    /// - Parameters:
    ///   - text: the phrase after all other rules.
    ///   - transcript: the same phrase as the engine wrote it.
    ///   - before: everything written so far in this session.
    public static func phrase(
        _ text: String, from transcript: String, after before: String, style: WritingStyle
    ) -> String {
        var text = text
        if text.last == ".", let heard = transcript.last(where: { !$0.isWhitespace }),
            heard.isLetter || heard.isNumber, !style.isCode
        {
            // The engine left the sentence open, so more is probably coming.
            text.removeLast()
        }
        if style == .terminal {
            // Also in a saved snippet: a line break would run the command.
            text = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        }
        guard let last = before.last, !text.isEmpty else { return text }
        if continuesSentence(before), !style.isCode { text = lowered(text, as: transcript) }
        return last.isWhitespace || text.first!.isWhitespace ? text : " " + text
    }

    private static func continuesSentence(_ before: String) -> Bool {
        guard let last = Fragment.split(String(before.suffix(60))).last else { return false }
        return !last.mark.contains { ".?!:…".contains($0) } && before.last?.isNewline != true
    }

    /// Takes back a capital that only marks the start of the phrase. A word that may
    /// be a name keeps it, unless the engine itself wrote it small.
    private static func lowered(_ text: String, as transcript: String) -> String {
        guard let word = Fragment.split(text).first, let heard = Fragment.split(transcript).first,
            word.key == heard.key, word.stem.first?.isUppercase == true,
            !word.stem.dropFirst().contains(where: \.isUppercase),
            heard.stem.first?.isLowercase == true || FormatterVocabulary.neverNames.contains(word.key),
            let index = text.firstIndex(where: \.isUppercase)
        else { return text }
        return text.replacingCharacters(in: index...index, with: text[index].lowercased())
    }
}

extension String {
    fileprivate func replacingCharacters(
        in range: ClosedRange<Index>, with other: String
    ) -> String {
        var copy = self
        copy.replaceSubrange(range, with: other)
        return copy
    }
}
