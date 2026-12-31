/// Fits a finished dictation to what already stands before the cursor.
///
/// A dictation is tidied as if it stood alone: it starts with a capital and has
/// nothing in front of it. In the middle of a sentence that is wrong. Only three
/// things are ever changed, all at the very start of the text:
///
/// - A space is added when the text would otherwise touch the word before it.
/// - The first capital goes when a sentence is plainly being carried on, and only
///   for everyday words such as "the", which are never names.
/// - A bullet or number that is already on the line is not written twice.
///
/// No word is added, removed or replaced. Where a case is unclear, the text is
/// left exactly as it was.
public enum CursorFit {
    /// - Parameter before: what stands before the cursor, at most a few hundred
    ///   characters. Empty when the field is empty.
    public static func fit(_ text: String, after before: String) -> String {
        guard let last = before.last else { return text }
        let line = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .last ?? ""
        let words = line.split(whereSeparator: \.isWhitespace)

        // An empty list item, such as "- " or "3. ", waits for its first words.
        if words.count == 1, let marker = words.first, isListMarker(marker) {
            let repeated = marker + " "
            let item = text.hasPrefix(repeated) ? String(text.dropFirst(repeated.count)) : text
            return last.isWhitespace ? item : " " + item
        }

        var result = text
        if carriesOnASentence(line) { lowercaseOpening(&result) }
        if needsSpace(before, result) { result = " " + result }
        return result
    }

    private static func isListMarker(_ word: Substring) -> Bool {
        if ["-", "•", "*"].contains(word) { return true }
        guard word.count <= 3, let end = word.last, end == "." || end == ")" else { return false }
        return word.count > 1 && word.dropLast().allSatisfy(\.isNumber)
    }

    /// Only a letter, a number or a comma says so for certain. After a new line, a
    /// colon or a full stop the capital stays. So it does after a line without any
    /// letters, such as the "1.2 " in front of a heading.
    private static func carriesOnASentence(_ line: Substring) -> Bool {
        guard line.contains(where: \.isLetter), let last = line.last(where: { !$0.isWhitespace }) else { return false }
        return last.isLetter || last.isNumber || last == "," || last == ";"
    }

    private static func lowercaseOpening(_ text: inout String) {
        let words = text.split(maxSplits: 2, whereSeparator: \.isWhitespace)
        guard let opening = words.first else { return }
        let word = Fragment(String(opening))
        guard word.openingMark.isEmpty, let first = word.stem.first, first.isUppercase,
            // "US" and "OK" are written that way on purpose.
            word.stem.dropFirst().allSatisfy({ !$0.isUppercase }),
            FormatterVocabulary.neverNames.contains(word.key)
                || FormatterVocabulary.casualOpenings.contains(word.key),
            !continuesATitle(words.dropFirst().first)
        else { return }
        text.replaceSubrange(text.startIndex...text.startIndex, with: first.lowercased())
    }

    /// "The Beatles": a second capital suggests a name that starts with "The".
    private static func continuesATitle(_ next: Substring?) -> Bool {
        guard let next, next.first?.isUppercase == true else { return false }
        return next != "I" && !next.hasPrefix("I'") && !next.hasPrefix("I’")
    }

    private static func needsSpace(_ before: String, _ text: String) -> Bool {
        guard let last = before.last, !last.isWhitespace, let first = text.first,
            first.isLetter || first.isNumber || "\"“‘([$€£".contains(first)
        else { return false }
        // An address or a path is being typed, where a space would break it.
        let token = before.split(whereSeparator: \.isWhitespace).last ?? ""
        if token.contains(where: { "@/\\".contains($0) }) || token.hasPrefix("www.") { return false }

        if last.isLetter || last.isNumber || ".,;:!?)]}”’…%".contains(last) { return true }
        // A straight quote closes if something is written right in front of it.
        guard last == "\"" || last == "'", let inner = before.dropLast().last else { return false }
        return !inner.isWhitespace && !"([{".contains(inner)
    }
}
