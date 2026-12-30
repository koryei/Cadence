/// A piece of text between spaces, including any punctuation attached to it.
struct Word {
    var text: String
    /// The line breaks that came before this word; empty for a normal space.
    var lineBreaksBefore: String

    var startsLine: Bool { !lineBreaksBefore.isEmpty }
    var isDash: Bool { ["-", "–", "—"].contains(text) }
    var isJoiner: Bool { ["and", "or"].contains(text.lowercased()) }
    var hasLetterOrNumber: Bool { text.contains { $0.isLetter || $0.isNumber } }

    /// The word without surrounding quotes, brackets and punctuation.
    var stem: Substring {
        var stem = text.drop { "\"“‘'([".contains($0) }
        while let last = stem.last, ",.?!;:…—\"”’')]".contains(last) { stem.removeLast() }
        return stem
    }

    /// Whether a new sentence certainly follows. Abbreviations, initials,
    /// numbers ("1. buy milk"), ellipses, file names and closing quotes
    /// (`"Stop!" he said`) are all uncertain, so they do not count.
    var clearlyEndsSentence: Bool {
        guard let mark = text.last, ".?!".contains(mark) else { return false }
        let stem = stem
        let marks = text[stem.endIndex...]
        let onlyEndMarks = mark == "." ? marks == "." : marks.allSatisfy { "?!".contains($0) }
        return onlyEndMarks && stem.isPlainWord && !isAbbreviation
            && !stem.allSatisfy(\.isNumber)
    }

    /// A looser test, used only to tell the pause "Um" from the surname "Um".
    var mayEndSentence: Bool {
        guard let mark = text.last else { return false }
        return ".?!…".contains(mark) && !isAbbreviation
    }

    private var isAbbreviation: Bool {
        guard text.last == "." else { return false }
        let stem = stem
        return stem.count == 1 || Vocabulary.abbreviations.contains(stem.lowercased())
    }

    /// Capitalises ordinary lowercase words only. "iPhone", "foo.bar()" and
    /// "mp3" stay as they are, as do words without a vowel, such as "npm".
    mutating func capitalise() {
        let stem = stem
        guard let first = stem.first,
            stem.isPlainWord,
            stem.allSatisfy({ !$0.isUppercase && !$0.isNumber }),
            stem.contains(where: { !$0.isASCII || "aeiouy".contains($0) })
        else { return }
        text.replaceSubrange(stem.startIndex...stem.startIndex, with: first.uppercased())
    }

    /// Reduces "word,," to "word," and "word,." to "word.". Ellipses and "?!"
    /// are deliberate, so they stay.
    mutating func reduceDoubledPunctuation() {
        let marks = text.reversed().prefix { ",.?!".contains($0) }
        guard marks.count > 1, text.dropLast(marks.count).isPlainWord,
            let last = marks.first, let first = marks.last
        else { return }

        let isRepeated = marks.allSatisfy { $0 == last }
        let replacement: Character
        if isRepeated, last != "." || marks.count == 2 {
            replacement = last
        } else if marks.count == 2, first == "," {
            replacement = last
        } else if marks.count == 2, last == ".", first != "." {
            replacement = first
        } else {
            return
        }
        text.removeLast(marks.count)
        text.append(replacement)
    }

    /// Takes over the punctuation of a hesitation removed after this word.
    ///
    /// One comma survives, because it may be doing real work: dropping it would
    /// turn "Let's eat, um, Grandma" into "Let's eat Grandma". It goes only
    /// after words like "I" and "were", where it can only have marked the pause.
    mutating func absorb(_ mark: String, before next: Word?) {
        let hadComma = text.last == ","
        let bare = hadComma ? String(text.dropLast()) : text
        let endsWithMark = bare.last.map { ".?!…:;,-–—".contains($0) } ?? true
        let endsWithQuotedMark =
            bare.last.map { "\"”’')]".contains($0) } == true
            && bare.dropLast().last.map { ".?!…,".contains($0) } == true
        let isFinalMark = [".", "?", "!"].contains(mark)

        if !isFinalMark, Self.commaOnlyMarksPause(after: bare.lowercased(), before: next) {
            text = bare
        } else if !mark.isEmpty, !endsWithMark, !endsWithQuotedMark {
            text = bare + mark
        }
    }

    private static func commaOnlyMarksPause(after word: String, before next: Word?) -> Bool {
        if Vocabulary.neverBeforeComma.contains(word) { return true }

        let following = next?.stem.lowercased().replacing("’", with: "'") ?? ""
        if Vocabulary.sometimesBeforeComma.contains(word) {
            return Vocabulary.determiners.contains(following)
        }
        // "We're" and "I'll" open a clause just as "we" and "I" do.
        let subject = String(following.prefix { $0 != "'" })
        return Vocabulary.rarelyBeforeComma.contains(word)
            && !Vocabulary.clauseOpenings.contains(following)
            && !Vocabulary.clauseOpenings.contains(subject)
    }
}

/// A standalone "um" or "uh", or a clear spelling variant such as "ummm".
struct Hesitation {
    /// The basic spelling: "um", "uh", "uhm" or "erm".
    let sound: String
    let isCapitalised: Bool
    /// The punctuation after it, if any.
    let mark: String

    /// Returns nil for anything else. That includes "umbrella" and "uh-huh",
    /// all capitals such as "UM" (a university), and a quoted "um".
    init?(_ word: Word) {
        let letters = word.text.prefix(while: \.isLetter)
        let mark = String(word.text[letters.endIndex...])
        guard ["", ",", ".", "?", "!", "...", "…", "—"].contains(mark),
            letters.dropFirst().allSatisfy(\.isLowercase)
        else { return nil }

        var sound = ""
        for letter in letters.lowercased() where letter != sound.last {
            sound.append(letter)
        }
        guard ["um", "uh", "uhm", "erm"].contains(sound) else { return nil }

        self.sound = sound
        self.isCapitalised = letters.first?.isUppercase == true
        self.mark = mark
    }
}

extension StringProtocol {
    /// Letters and numbers, with inner apostrophes and hyphens allowed. This
    /// excludes web addresses, file names, decimals and code.
    var isPlainWord: Bool {
        guard let first, first.isLetter || first.isNumber else { return false }
        return allSatisfy { $0.isLetter || $0.isNumber || "'’-".contains($0) }
    }
}
