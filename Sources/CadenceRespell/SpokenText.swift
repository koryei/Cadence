/// A transcript taken apart into words, the marks on them and the space
/// between them, so that a replacement can be made without touching anything
/// it did not mean to.
struct SpokenText {
    /// The words, in order. Everything else in the text is in a word's `gap`.
    let units: [Unit]
    /// Whatever followed the last word: a full stop, a line break, nothing.
    let trailing: String

    struct Unit {
        /// The text between the previous word and this one, kept exactly.
        let gap: String
        /// The word as written, with any marks stuck to it, such as "GitHub's".
        let text: String
        /// The word without a trailing possessive.
        let stem: String
        /// "'s" or "’s" when the word had one, otherwise empty.
        let possessive: String
        /// Lower-case letters and digits only, which is what sound is made of.
        let letters: String
        /// The ASCII letters of `letters`, upper case, ready for the phonetic
        /// pass without making a string out of them.
        let letterBytes: [UInt8]
        /// Whether every letter is a capital, as in "NOTE".
        let isAllCaps: Bool
        /// Whether a full stop, question mark or exclamation mark follows.
        var endsSentence: Bool
    }

    static func split(_ text: String) -> SpokenText {
        var units: [Unit] = []
        var gap = ""
        var word = ""

        for character in text {
            if isWordCharacter(character) {
                word.append(character)
            } else {
                if !word.isEmpty {
                    units.append(unit(gap: gap, text: word))
                    gap = ""
                    word = ""
                }
                gap.append(character)
            }
        }
        if !word.isEmpty {
            units.append(unit(gap: gap, text: word))
            gap = ""
        }

        // A word ends a sentence when the text that follows it begins with a
        // mark that can end one. This is how the words around a name are kept
        // to the sentence the name is in.
        for index in units.indices {
            let following = index + 1 < units.count ? units[index + 1].gap : gap
            units[index].endsSentence = isSentenceMark(following.trimmed.first)
        }
        return SpokenText(units: units, trailing: gap)
    }

    /// Whether a replacement may cover more than one word. Two words are only
    /// joined when nothing but space, or a hyphen, stands between them: a comma
    /// or a full stop is a real break, and "a tale, scale by two" must not
    /// become one name.
    func canJoin(_ index: Int) -> Bool {
        guard index + 1 < units.count else { return false }
        let gap = units[index + 1].gap
        if gap.allSatisfy(\.isWhitespace) { return !units[index].endsSentence }
        return gap.trimmed == "-"
    }

    /// The letters of the words from `start` up to `end`, run together the way
    /// they are said, which is how "tale scale" becomes "talescale".
    func letters(from start: Int, to end: Int) -> String {
        var joined = ""
        for unit in units[start..<end] { joined += unit.letters }
        return joined
    }

    /// Whether the word at this index closes a sentence.
    func endsSentence(_ index: Int) -> Bool { units[index].endsSentence }

    // MARK: - Helpers

    private static func unit(gap: String, text: String) -> Unit {
        let letters = text.filter { $0.isLetter || $0.isNumber }
        let isPossessive = letters.count > 2 && (text.hasSuffix("'s") || text.hasSuffix("’s"))
        return Unit(
            gap: gap,
            text: text,
            stem: isPossessive ? String(text.dropLast(2)) : text,
            possessive: isPossessive ? String(text.suffix(2)) : "",
            letters: (isPossessive ? String(letters.dropLast(1)) : letters).lowercased(),
            letterBytes: (isPossessive ? String(letters.dropLast(1)) : letters).utf8
                .filter { $0 >= 0x41 && $0 <= 0x5A || $0 >= 0x61 && $0 <= 0x7A }
                .map { $0 >= 0x61 ? $0 - 0x20 : $0 },
            // One letter is enough: "A" in an all-capitals sentence counts, and
            // leaving it out once let "I WONDER HOW" match a name.
            isAllCaps: !letters.isEmpty && letters == letters.uppercased(),
            endsSentence: false)
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "'" || character == "’"
    }

    private static func isSentenceMark(_ character: Character?) -> Bool {
        guard let character else { return false }
        return ".!?…".contains(character)
    }
}
