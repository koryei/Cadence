/// Repairs the line breaks that a pause leaves in the middle of a sentence.
///
/// Speech reaches us as words, and a long pause can be written down as a line
/// break even though the sentence carries on. No writer would break a line in
/// the middle of a sentence, so those breaks become the space they really were.
///
/// A break that lands on the end of a sentence is kept. So is one after a
/// colon, and so are paragraph breaks. We cannot tell a lucky pause from a
/// deliberate break, and keeping a break costs nothing while removing the wrong
/// one would join two paragraphs.
enum LineBreaks {
    /// Every break becomes a space. See `TranscriptFormatter.joinSegments`.
    static func removeAll(from fragments: inout [Fragment]) {
        for index in fragments.indices.dropFirst()
        where fragments[index].spacing == .line || fragments[index].spacing == .paragraph {
            fragments[index].spacing = .space
            // After any mark that could end a sentence, the capital may be right.
            if !fragments[index - 1].mark.contains(where: { ".?!:…".contains($0) }) {
                lowerSpuriousCapital(at: index, in: &fragments)
            }
        }
    }

    static func repair(_ fragments: inout [Fragment]) {
        for index in fragments.indices.dropFirst() where fragments[index].spacing == .line {
            guard !keepsBreak(after: fragments[index - 1], before: fragments[index]) else {
                continue
            }
            fragments[index].spacing = .space
            lowerSpuriousCapital(at: index, in: &fragments)
        }
    }

    private static func keepsBreak(after previous: Fragment, before next: Fragment) -> Bool {
        if previous.endsSentence { return true }
        if previous.text.hasSuffix(":") { return true }
        // A bullet always starts its own line, however the sentence ended.
        if next.isBulletMarker || next.isListNumber { return true }
        return false
    }

    /// The capital that a broken line usually brings with it is a leftover, not
    /// a decision: the sentence had not finished, so "As always" was part of
    /// "the newsletter as always".
    ///
    /// Only words that are never names are lowered. Anything else keeps its
    /// capital, because a name written small is a worse error than a stray
    /// capital.
    private static func lowerSpuriousCapital(at index: Int, in fragments: inout [Fragment]) {
        let stem = fragments[index].stem
        guard let first = stem.first,
            first.isUppercase,
            stem.allSatisfy(\.isLetter),
            !stem.dropFirst().contains(where: \.isUppercase),
            FormatterVocabulary.neverNames.contains(stem.asciiLowercase)
        else { return }
        fragments[index].text.replaceSubrange(
            stem.startIndex...stem.startIndex, with: first.lowercased())
    }
}
