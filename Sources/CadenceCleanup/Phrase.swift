/// A piece of text small enough to compare: a word, a space or a symbol.
struct Token {
    enum Kind { case word, possessive, gap, symbol }

    let kind: Kind
    let text: Substring
    /// The form used for comparing, so that "Corey-Eye" matches "corey eye".
    let key: String

    var isWordLike: Bool { kind == .word || kind == .possessive }

    /// Marks that hold an address, path or file name together when they stand
    /// between two words, as in "koryei.com".
    var isConnector: Bool { [".", "/", "\\", "@", "_"].contains(key) }

    /// Splits text without losing anything: joining every `text` restores it.
    static func split(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var start = text.startIndex

        while start < text.endIndex {
            let character = text[start]
            var end = text.index(after: start)

            if character.isPartOfWord {
                while end < text.endIndex {
                    let next = text.index(after: end)
                    // An apostrophe belongs to the word only when inside it.
                    let isInnerApostrophe =
                        text[end].isApostrophe && next < text.endIndex && text[next].isPartOfWord
                    guard text[end].isPartOfWord || isInnerApostrophe else { break }
                    end = next
                }
                appendWord(text[start..<end], to: &tokens)
            } else if character.isPlainSpace {
                while end < text.endIndex, text[end].isPlainSpace { end = text.index(after: end) }
                tokens.append(Token(kind: .gap, text: text[start..<end], key: " "))
            } else {
                // Whisper may write "corey eye" as "corey-eye". Elsewhere a
                // hyphen has its own meaning, as in "-5" or the grade "C-".
                let isHyphen =
                    character == "-" && tokens.last?.isWordLike == true
                    && end < text.endIndex && text[end].isPartOfWord
                tokens.append(
                    Token(
                        kind: isHyphen ? .gap : .symbol, text: text[start..<end],
                        key: isHyphen ? " " : character.isApostrophe ? "'" : String(character)))
            }
            start = end
        }
        return tokens
    }

    /// Separates "Sam's" into "Sam" and "'s", so the name alone can match.
    private static func appendWord(_ word: Substring, to tokens: inout [Token]) {
        let ending = word.suffix(2)
        let isPossessive =
            word.count > 2 && ending.first!.isApostrophe && ending.last!.lowercased() == "s"
        let stem = isPossessive ? word.dropLast(2) : word
        let key = String(stem.lowercased().map { $0.isApostrophe ? "'" : $0 })

        tokens.append(Token(kind: .word, text: stem, key: key))
        if isPossessive { tokens.append(Token(kind: .possessive, text: ending, key: "'s")) }
    }
}

/// A phrase in comparable form: ignoring case, spacing and final punctuation.
struct Phrase: Hashable, Sendable {
    let keys: [String]

    /// Returns nil when there is no letter or number to listen for.
    init?(_ text: String) {
        var tokens = Token.split(text.trimmed)[...]
        while let last = tokens.last, last.kind == .gap || last.key.isSentenceMark {
            tokens.removeLast()
        }
        guard tokens.contains(where: \.isWordLike) else { return nil }
        keys = tokens.map(\.key)
    }

    init(_ tokens: ArraySlice<Token>) { keys = tokens.map(\.key) }
}

extension String {
    var isSentenceMark: Bool { [".", ",", "?", "!", "…"].contains(self) }

    /// Without the spaces and line breaks around it.
    var trimmed: String {
        guard let first = firstIndex(where: { !$0.isWhitespace }),
            let last = lastIndex(where: { !$0.isWhitespace })
        else { return "" }
        return String(self[first...last])
    }
}

extension Character {
    fileprivate var isPartOfWord: Bool { isLetter || isNumber }
    fileprivate var isApostrophe: Bool { self == "'" || self == "’" }
    fileprivate var isPlainSpace: Bool { isWhitespace && !isNewline }
}
