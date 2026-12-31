/// A piece of text between spaces, plus the spacing that came before it.
///
/// Formatting is a series of small rewrites: a spoken command becomes a mark, a
/// correction removes the words before it, a number becomes a numeral. Keeping
/// the spacing with the piece, rather than inside one long string, means a step
/// can remove a piece without leaving a double space behind or breaking a line
/// in the wrong place.
struct Fragment {
    /// Changing the text re-derives the pieces read from it, so that the rules
    /// never have to pull a word apart twice. Splitting a word into its mark,
    /// its word and its lowercase key costs a few microseconds on Linux, and the
    /// rules ask for them thousands of times in one dictation.
    var text: String {
        didSet {
            guard text != oldValue else { return }
            derive()
        }
    }

    /// What separates this piece from the one before it.
    var spacing: Spacing

    /// The text without its surrounding marks, kept in step with `text`.
    private(set) var stem: Substring
    /// `stem` in lowercase, for comparisons.
    private(set) var key: String
    /// The punctuation after the stem, such as ",", and before it, such as an
    /// opening quote.
    private(set) var mark: String
    private(set) var openingMark: String
    /// The answers the rules ask for over and over. They cost a scan each, so
    /// they are worked out once, when the text changes.
    private(set) var isPlainWord = false
    private(set) var hasLetterOrNumber = false
    private(set) var endsSentence = false
    /// Whether this word is part of a spoken number, such as "twenty".
    private(set) var isNumberWord = false

    init(_ text: String, spacing: Spacing = .space) {
        self.text = text
        self.spacing = spacing
        self.stem = ""
        self.key = ""
        self.mark = ""
        self.openingMark = ""
        derive()
    }

    private mutating func derive() {
        stem = Self.stemOf(text)
        key = stem.asciiLowercase
        mark = String(text[stem.endIndex...])
        openingMark = String(text[..<stem.startIndex])
        isPlainWord = stem.isPlainWord
        hasLetterOrNumber = text.utf8.contains(where: Fragment.isWordByte)
        endsSentence = Self.endsSentence(stem: stem, mark: mark)
        isNumberWord = SpokenNumbers.isNumberWord(key: key)
    }

    enum Spacing: Equatable {
        /// The first piece, or a mark that belongs to the piece before it.
        case none
        case space
        /// A single line break.
        case line
        /// A blank line, which is a paragraph break.
        case paragraph
    }
}

extension Fragment {
    /// Splits text at whitespace. Runs of spaces and tabs become one space, a
    /// single line break stays a line, and two or more become a paragraph
    /// break. Space before the first piece and after the last is dropped.
    static func split(_ text: String) -> [Fragment] {
        var fragments: [Fragment] = []
        var current = ""
        var lineBreaks = 0
        var sawSpacing = false

        func flush() {
            guard !current.isEmpty else { return }
            let spacing: Spacing
            if fragments.isEmpty {
                spacing = .none
            } else if lineBreaks >= 2 {
                spacing = .paragraph
            } else if lineBreaks == 1 {
                spacing = .line
            } else {
                spacing = sawSpacing ? .space : .none
            }
            fragments.append(Fragment(current, spacing: spacing))
            current = ""
            lineBreaks = 0
            sawSpacing = false
        }

        for character in text {
            if character.isWhitespace {
                flush()
                sawSpacing = true
                if character.isNewline { lineBreaks += 1 }
            } else {
                current.append(character)
            }
        }
        flush()
        return fragments
    }

    /// Joins the pieces back into one string, using each piece's spacing. An
    /// empty piece, left behind when a pause mark was taken away, disappears
    /// with its spacing, so no double space or trailing space survives.
    static func join(_ fragments: [Fragment]) -> String {
        var result = ""
        for fragment in fragments where !fragment.text.isEmpty {
            if !result.isEmpty {
                switch fragment.spacing {
                case .none: break
                case .space: result += " "
                case .line: result += "\n"
                case .paragraph: result += "\n\n"
                }
            }
            result += fragment.text
        }
        return result
    }
}

extension Fragment {
    /// The text without surrounding quotes and punctuation, keeping its case.
    /// A leading dash is dropped too, so that the word after a bullet or a dash
    /// is read as the word it is.
    ///
    /// This walks bytes rather than characters. On Linux a character comparison
    /// costs about a hundred nanoseconds, which would show up in a dictation's
    /// budget when every word is taken apart; the only characters outside ASCII
    /// that need to be recognised are the few marks listed below.
    private static func stemOf(_ text: String) -> Substring {
        let bytes = text.utf8
        var start = bytes.startIndex
        var end = bytes.endIndex

        while start < end {
            if isLeadingMark(bytes[start]) {
                start = bytes.index(after: start)
            } else if bytes.distance(from: start, to: end) >= 3,
                isThreeByteMark(bytes, at: start)
            {
                start = bytes.index(start, offsetBy: 3)
            } else {
                break
            }
        }
        while end > start {
            let before = bytes.index(before: end)
            if isTrailingMark(bytes[before]) {
                end = before
            } else if bytes.distance(from: start, to: end) >= 3,
                isThreeByteMark(bytes, at: bytes.index(end, offsetBy: -3))
            {
                end = bytes.index(end, offsetBy: -3)
            } else {
                break
            }
        }
        return text[start..<end]
    }

    private static func isLeadingMark(_ byte: UInt8) -> Bool {
        // A quote, bracket or dash, and the space after a bullet.
        byte == 34 || byte == 39 || byte == 40 || byte == 91 || byte == 123 || byte == 45
            || byte == 32
    }

    private static func isTrailingMark(_ byte: UInt8) -> Bool {
        byte == 44 || byte == 46 || byte == 63 || byte == 33 || byte == 59 || byte == 58
            || byte == 45 || byte == 34 || byte == 39 || byte == 41 || byte == 93 || byte == 125
    }

    /// The three-byte marks: “ ” ‘ ’ – — …
    private static func isThreeByteMark(_ bytes: String.UTF8View, at first: String.Index) -> Bool {
        guard let second = bytes.index(first, offsetBy: 1, limitedBy: bytes.endIndex),
            second < bytes.endIndex,
            let third = bytes.index(second, offsetBy: 1, limitedBy: bytes.endIndex),
            third < bytes.endIndex
        else { return false }
        let last = bytes[third]
        return bytes[first] == 0xE2 && bytes[second] == 0x80
            && (last == 0x98 || last == 0x99 || last == 0x93 || last == 0x94 || last == 0x9C
                || last == 0x9D || last == 0xA6)
    }

    /// Whether a sentence certainly ends here. Abbreviations, initials, bare
    /// list numbers ("1.") and closing quotes are uncertain, so they do not
    /// count.
    private static func endsSentence(stem: Substring, mark: String) -> Bool {
        guard let last = mark.last, ".?!".contains(last) else { return false }
        // A mark written on its own, which is how a spoken "period" arrives.
        if stem.isEmpty { return true }
        // A figure counts: "it came to $35." ends a sentence, whatever the
        // characters in it.
        guard stem.isPlainWord || stem.contains(where: \.isLetter) || looksLikeFigure(stem) else {
            return false
        }
        let onlyEndMarks = last == "." ? mark == "." : mark.allSatisfy { "?!".contains($0) }
        guard onlyEndMarks else { return false }
        // A bare single digit is a number in a list ("1. buy milk"), not the end
        // of a sentence. A date or a count has more than one digit.
        if stem.allSatisfy(\.isNumber), stem.count < 2 { return false }
        if last == "." {
            // "a.m." and "S.A.T." end in a full stop wherever they stand.
            if stem.contains("."), stem.split(separator: ".").allSatisfy({ $0.count == 1 }) {
                return stem.contains(where: \.isNumber)
            }
            let word = stem.asciiLowercase
            if stem.count == 1 || FormatterVocabulary.abbreviations.contains(word) { return false }
        }
        return true
    }

    var isDash: Bool { ["-", "–", "—"].contains(text) }

    /// A dash or a dot written on its own, which is how a bullet begins.
    var isBulletMarker: Bool { text == "-" || text == "•" }

    /// "1." at the start of a line.
    var isListNumber: Bool {
        spacing != .space && mark == "." && openingMark.isEmpty && stem.count == 1
            && stem.allSatisfy(\.isNumber)
    }

    /// A figure this module wrote: "25", "4,000", "$35", "15%", "March 5" or
    /// "3:30 PM". Used only to tell prose from a file name or a web address.
    var isFigure: Bool { Self.looksLikeFigure(stem) }

    private static func looksLikeFigure(_ stem: Substring) -> Bool {
        guard let first = stem.utf8.first,
            (48...57).contains(first) || "$€¥".utf8.contains(first)
        else { return false }
        return stem.utf8.allSatisfy {
            (48...57).contains($0) || $0 == 32 || ",:%$€¥APM".utf8.contains($0)
        }
    }

    /// Capitalises an ordinary lowercase word. "iPhone", "mp3" and "$35" are
    /// left alone, as are words without a vowel, such as "npm".
    mutating func capitalise() {
        let stem = stem
        guard let first = stem.first,
            stem.isPlainWord,
            stem.allSatisfy({ !$0.isUppercase && !$0.isNumber }),
            stem.contains(where: { !$0.isASCII || "aeiouy".contains($0) })
        else { return }
        text.replaceSubrange(stem.startIndex...stem.startIndex, with: first.uppercased())
    }

    /// Drops a comma, semicolon or colon at the end, which a removed pause or
    /// command may have left behind. Full stops are kept.
    mutating func dropTrailingPauseMark() {
        guard let last = text.last, ",;:".contains(last) else { return }
        text.removeLast()
    }
}

extension Fragment {
    /// A byte that can be part of a word: a letter, a number, or any byte of a
    /// character outside ASCII.
    static func isWordByte(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
            || byte >= 128
    }
}

extension StringProtocol {
    /// Letters and numbers, with inner apostrophes and hyphens allowed.
    var isPlainWord: Bool {
        guard let first = utf8.first, Fragment.isWordByte(first) else { return false }
        return utf8.allSatisfy { Fragment.isWordByte($0) || $0 == 39 || $0 == 45 }
    }

    /// Lowercase without the full Unicode mapping. See `Fragment.key`.
    var asciiLowercase: String {
        var result = ""
        result.unicodeScalars.reserveCapacity(utf8.count)
        for scalar in unicodeScalars {
            if scalar.value >= 65, scalar.value <= 90 {
                result.unicodeScalars.append(UnicodeScalar(UInt8(scalar.value + 32)))
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
