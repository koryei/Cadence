/// Double Metaphone, the phonetic scheme published by Lawrence Philips in 2000.
///
/// It turns a word into up to two keys, one for each established English
/// pronunciation, so that spellings that sound alike produce the same key:
/// "clawed" and "Claude" both give "KLT", and "tale" and "tail" both give "TL".
/// The scheme is a set of hand-written rules about letter combinations, which is
/// why it needs no model, no data and no dependency, and why it costs a few
/// microseconds per word.
///
/// The rules follow the published description with five departures, each
/// recorded here because it changes which words are found to sound alike:
///
/// - Keys run to eight sounds instead of four. Philips cut them short for
///   matching surnames, which is right there and wrong here: at four,
///   "enters the" and "anthropic" are both "ANTR".
/// - Each word is keyed on its own, so the rules that need a space in a name
///   ("van ", "von ", "san ") never fire. They only choose between a "k" and an
///   "x" sound, and no name in the list needs them.
/// - A secondary key may run out of sounds without stopping the primary one, so
///   a short second pronunciation cannot truncate the first.
/// - Where the published rules step over a letter they never accounted for, one
///   letter is stepped over instead, so no sound is silently lost.
/// - A doubled consonant is said once, so "settle" is "STL" and not "STTL".
enum DoubleMetaphone {
    /// Keys are cut to eight sounds, which is longer than any English word has,
    /// so in practice nothing is cut.
    ///
    /// Philips cut keys to four letters, which is right for finding a name in a
    /// list of names. It is wrong here: a four-letter key throws away too much
    /// of a longer phrase, and "enters the" then reduces to the same four
    /// letters as "anthropic". Comparing the whole key is what keeps a phrase
    /// from being mistaken for a name.
    static let maximumSounds = PhoneticKey.maximumSounds

    /// The sounds in a word, with everything else removed. Digits and marks are
    /// dropped, so "GitHub" and "Node.js" reduce to the letters that are said.
    static func key(of word: String) -> PhoneticKey {
        var letters: [UInt8] = []
        letters.reserveCapacity(word.count)
        for byte in word.utf8 where isLetter(byte) {
            letters.append(byte >= 0x61 && byte <= 0x7A ? byte - 0x20 : byte)
        }
        return key(of: letters)
    }

    /// The same, for sounds already collected as upper-case ASCII letters. The
    /// respeller joins the words of a span itself, and a byte array it can grow
    /// and reuse is what keeps the pass under its budget.
    static func key(of letters: [UInt8]) -> PhoneticKey {
        guard !letters.isEmpty else { return .empty }
        var builder = Builder(letters)
        return builder.build()
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
    }
}

// MARK: - The rules

extension DoubleMetaphone {
    private struct Builder {
        private let letters: [UInt8]
        private let length: Int
        /// Slavic and Germanic names follow slightly different rules, and the
        /// result has to be decided once, before the rules run.
        private let isSlavoGermanic: Bool
        private var position = 0
        private var firstValue: UInt64 = 0
        private var secondValue: UInt64 = 0
        private var firstSounds = 0
        private var secondSounds = 0

        init(_ letters: [UInt8]) {
            self.letters = letters
            self.length = letters.count
            // Decided from the bytes rather than a copy of them, because this
            // runs for every word pair in a sentence.
            var isSlavoGermanic = false
            for (index, byte) in letters.enumerated() {
                if byte == UInt8(ascii: "W") || byte == UInt8(ascii: "K") {
                    isSlavoGermanic = true
                } else if byte == UInt8(ascii: "C"), index + 1 < letters.count,
                    letters[index + 1] == UInt8(ascii: "Z")
                {
                    isSlavoGermanic = true
                } else if byte == UInt8(ascii: "W"), index + 3 < letters.count,
                    letters[index + 1] == UInt8(ascii: "I"),
                    letters[index + 2] == UInt8(ascii: "T"), letters[index + 3] == UInt8(ascii: "Z")
                {
                    isSlavoGermanic = true
                }
            }
            self.isSlavoGermanic = isSlavoGermanic
        }

        mutating func build() -> PhoneticKey {
            // A silent first letter, as in "knight", "gnome", "write" and "psalm".
            if has(0, "GN", "KN", "PN", "WR", "PS") { position = 1 }

            while position < length,
                firstSounds < DoubleMetaphone.maximumSounds
                    || secondSounds < DoubleMetaphone.maximumSounds
            {
                switch Character(UnicodeScalar(letters[position])) {
                case "A", "E", "I", "O", "U", "Y":
                    // Every word opens with a vowel sound, so the first vowel is
                    // recorded as "A" whatever it is. Later vowels are not sounds.
                    if position == 0 { add("A") }
                    position += 1
                case "B": consumeB()
                case "C": consumeC()
                case "D": consumeD()
                case "F": add("F"); skipDouble("F")
                case "G": consumeG()
                case "H": consumeH()
                case "J": consumeJ()
                case "K": add("K"); skipDouble("K")
                case "L": consumeL()
                case "M": consumeM()
                case "N": add("N"); skipDouble("N")
                case "P": consumeP()
                case "Q": add("K"); skipDouble("Q")
                case "R": consumeR()
                case "S": consumeS()
                case "T": consumeT()
                case "V": add("F"); skipDouble("V")
                case "W": consumeW()
                case "X": consumeX()
                case "Z": consumeZ()
                default: position += 1
                }
            }
            return PhoneticKey(
                primaryValue: firstValue, secondaryValue: secondValue,
                primarySounds: firstSounds, secondarySounds: secondSounds)
        }

        // MARK: - Rules, one letter at a time

        private mutating func consumeB() {
            // The silent "b" in "dumb" was already stepped over by "m".
            add("P")
            position += isAt(position + 1, "B") ? 2 : 1
        }

        private mutating func consumeC() {
            // German "-ach", as in "Bach" and "Machen", but not before a soft
            // vowel, which is French or Italian instead.
            if position > 1, !isVowel(position - 2), has(position - 1, "ACH"),
                !isAt(position + 2, "I"), !isAt(position + 2, "E") || has(position - 2, "BACHER", "MACHER")
            {
                add("K")
                position += 2
                return
            }
            // "Caesar" is the one Latin word that opens with an "s" sound.
            if position == 0, has(position, "CAESAR") {
                add("S")
                position += 2
                return
            }
            // Italian "chianti" keeps its "k".
            if has(position, "CHIA") {
                add("K")
                position += 2
                return
            }
            if has(position, "CH") {
                consumeCBeforeH()
                return
            }
            // Polish "czerny", but not "wicz".
            if has(position, "CZ"), !has(position - 2, "WICZ") {
                add("S", "X")
                position += 2
                return
            }
            // Italian "focaccia".
            if has(position + 1, "CIA") {
                add("X")
                position += 3
                return
            }
            // A doubled "c", except in "McClellan".
            if has(position, "CC"), !(position == 1 && isAt(0, "M")) {
                if has(position + 2, "I", "E", "H"), !has(position + 2, "HU") {
                    // "accident" and "succeed" sound like "ks"; other Italian
                    // names such as "bertucci" sound like "ch".
                    if (position == 1 && isAt(position - 1, "A")) || has(position - 1, "UCCEE", "UCCES") {
                        add("K", "S")
                    } else {
                        add("X")
                    }
                    position += 3
                    return
                }
                add("K")
                position += 2
                return
            }
            if has(position, "CK", "CG", "CQ") {
                add("K")
                position += 2
                return
            }
            // Italian "cio", "cie" and "cia" sound like "ch"; English "ci" and
            // "ce" sound like "s".
            if has(position, "CI", "CE", "CY") {
                add("S", has(position, "CIO", "CIE", "CIA") ? "X" : nil)
                position += 2
                return
            }
            add("K")
            position += has(position + 1, "C", "K", "Q") && !has(position + 1, "CE", "CI") ? 2 : 1
        }

        private mutating func consumeCBeforeH() {
            // "Chae" and "michael" keep a hard "k".
            if position > 0, has(position, "CHAE") {
                add("K", "X")
                position += 2
                return
            }
            // Greek roots: "chemistry", "character", "charisma", "chorus". The
            // letter after the "h" is what decides, so the test starts at
            // `position + 1`. "Chore" is the one exception.
            if position == 0,
                has(position + 1, "HARAC", "HARIS", "HOR", "HYM", "HIA", "HEM"),
                !has(0, "CHORE")
            {
                add("K")
                position += 2
                return
            }
            // Germanic and Greek "ch" for a "kh" sound, as in "bachtold" and
            // "orchestra", but not "architect" or "orchid". A "ch" at the end of
            // a word after a vowel is hard too, as in "koch" and "blech".
            let isHard: Bool =
                has(0, "SCH") || has(position - 2, "ORCHES", "ARCHIT", "ORCHID")
                || isAt(position + 2, "T") || isAt(position + 2, "S")
                || (isAt(position - 1, "AOU") && position + 2 == length)
            if isHard {
                add("K")
            } else if position > 0 {
                // A name after "Mc" keeps its hard sound; otherwise it is "x".
                add(has(0, "MC") ? "K" : "X", has(0, "MC") ? nil : "K")
            } else {
                add("X")
            }
            position += 2
        }

        private mutating func consumeD() {
            if has(position, "DG") {
                // "edge" and "bridge" say "j"; "edgar" says "dg".
                if has(position + 2, "I", "E", "Y") {
                    add("J")
                    position += 3
                } else {
                    add("T", "K")
                    position += 2
                }
                return
            }
            add("T")
            position += has(position, "DT", "DD") ? 2 : 1
        }

        private mutating func consumeG() {
            if isAt(position + 1, "H") {
                consumeGBeforeH()
                return
            }
            if isAt(position + 1, "N") {
                // "sign" and "gnome" end in an "n" sound; a Germanic name such
                // as "agnese" may keep the "g" as well.
                if position == 1, isVowel(0), !isSlavoGermanic {
                    add("K", "N")
                } else if !has(position + 2, "EY"), !isSlavoGermanic {
                    add("N", "K")
                } else {
                    add("K", "N")
                }
                position += 2
                return
            }
            // Italian "tagliaro" keeps the "gl".
            if has(position + 1, "LI"), !isSlavoGermanic {
                add("K", "L")
                position += 2
                return
            }
            // "Gertrude" and "Gilbert" open hard, but "geranium" is soft.
            if position == 0,
                isAt(position + 1, "Y")
                    || has(
                        position + 1, "ES", "EP", "EB", "EL", "EY", "IB", "IL", "IN", "IE", "EI",
                        "ER")
            {
                add("K", "J")
                position += 2
                return
            }
            if (has(position + 1, "ER") || isAt(position + 1, "Y")),
                !has(0, "DANGER", "RANGER", "MANGER"), !has(position - 1, "E", "I"),
                !has(position - 1, "RGY", "OGY")
            {
                add("K", "J")
                position += 2
                return
            }
            // Italian "biaggi" and "oggi".
            if has(position + 1, "E", "I", "Y") || has(position - 1, "AGGI", "OGGI") {
                if has(0, "SCH"), has(position + 1, "ET") {
                    add("K")
                } else if has(position + 1, "IER") {
                    add("J")
                } else {
                    add("J", "K")
                }
                position += 2
                return
            }
            add("K")
            position += isAt(position + 1, "G") ? 2 : 1
        }

        private mutating func consumeGBeforeH() {
            if position > 0, !isVowel(position - 1) {
                // "ghost" and "dinghy" keep a "k".
                add("K")
            } else if position == 0 {
                // "ghislane" is soft, "ghost" is hard.
                add(isAt(position + 2, "I") ? "J" : "K")
            } else if !has(position - 2, "B", "H", "D"), !has(position - 3, "B", "H", "D"),
                !has(position - 4, "B", "H")
            {
                if position > 2, isAt(position - 1, "U"), has(position - 3, "C", "G", "L", "R", "T") {
                    // "laugh" and "cough" say "f".
                    add("F")
                } else if !isAt(position - 1, "I") {
                    add("K")
                }
            }
            position += 2
        }

        private mutating func consumeH() {
            // An "h" is only a sound when it opens the word or sits between two
            // vowel sounds, so the "h" in "Sarah" is silent.
            if (position == 0 || isVowel(position - 1)), isVowel(position + 1) {
                add("H")
                position += 2
            } else {
                position += 1
            }
        }

        private mutating func consumeJ() {
            // Spanish "jose" says "h".
            if has(position, "JOSE") {
                add("J", "H")
                position += 1
                return
            }
            if position == 0 {
                add("J", "A")
            } else if isVowel(position - 1), !isSlavoGermanic,
                isAt(position + 1, "A") || isAt(position + 1, "O")
            {
                // Spanish "bajada" and "gujot".
                add("J", "H")
            } else if position == length - 1 {
                // "sanj", "bijou".
                add("J")
            } else if !has(position + 1, "L", "T", "K", "S", "N", "M", "B", "Z") {
                add("J")
            }
            position += isAt(position + 1, "J") ? 2 : 1
        }

        private mutating func consumeL() {
            if isAt(position + 1, "L") {
                // Spanish "cabrillo" and "gallegos" say "ly" at the end.
                if (position == length - 3 && has(position - 1, "ILLO", "ILLA", "ALLE"))
                    || ((has(length - 2, "AS", "OS") || has(length - 1, "A", "O"))
                        && has(position - 1, "ALLE"))
                {
                    add("L", "")
                    position += 2
                    return
                }
                position += 2
            } else {
                position += 1
            }
            add("L")
        }

        private mutating func consumeM() {
            // The "b" in "dumb" and "thumb" is silent, and is stepped over here.
            if has(position - 1, "UMB"), position + 2 == length || has(position + 2, "ER") {
                position += 2
            } else {
                position += isAt(position + 1, "M") ? 2 : 1
            }
            add("M")
        }

        private mutating func consumeP() {
            if isAt(position + 1, "H") {
                add("F")
                position += 2
                return
            }
            add("P")
            position += has(position + 1, "P", "B") ? 2 : 1
        }

        private mutating func consumeR() {
            // French "rogier" ends with a silent "r", but "hochmeier" does not.
            if position == length - 1, !isSlavoGermanic, has(position - 2, "IE"),
                !has(position - 4, "ME", "MA")
            {
                add("", "R")
            } else {
                add("R")
            }
            position += isAt(position + 1, "R") ? 2 : 1
        }

        private mutating func consumeS() {
            // "island", "isle" and "carlisle" keep a silent "s".
            if has(position - 1, "ISL", "YSL") {
                position += 1
                return
            }
            // "sugar" and "sure" open with "sh".
            if position == 0, has(position, "SUGAR") {
                add("X", "S")
                position += 1
                return
            }
            if has(position, "SH") {
                // Germanic "sh" is a plain "s"; English "sh" is "x".
                add(has(position + 1, "HEIM", "HOEK", "HOLM", "HOLZ") ? "S" : "X")
                position += 2
                return
            }
            // Italian and Armenian "sio" and "sione".
            if has(position, "SIO", "SIA", "SIAN") {
                add("S", isSlavoGermanic ? nil : "X")
                position += 3
                return
            }
            // English "smith" and "snider" open with a plain "s"; the "x" sound
            // belongs to "szabo" and "schmidt".
            if position == 0, has(position + 1, "M", "N", "L", "W") {
                add("S", "X")
                position += isAt(position + 1, "Z") ? 2 : 1
                return
            }
            if has(position, "SC") {
                consumeSBeforeC()
                return
            }
            // French "resnais" ends in a silent "s".
            if position == length - 1, has(position - 2, "AI", "OI") {
                add("", "S")
            } else {
                add("S")
            }
            position += has(position + 1, "S", "Z") ? 2 : 1
        }

        private mutating func consumeSBeforeC() {
            if isAt(position + 2, "H") {
                if has(position + 3, "OO", "ER", "EN", "UY", "ED", "EM") {
                    // "schermerhorn" and "schenker" say "sk"; the rest say "s".
                    add(has(position + 3, "ER", "EN") ? "X" : "S", "K")
                } else if position == 0, !isVowel(3), !isAt(3, "W") {
                    add("X", "S")
                } else {
                    add("X")
                }
                position += 3
                return
            }
            // "scientist" says "s"; "skinson" says "sk".
            if has(position + 2, "I", "E", "Y") {
                add("S")
            } else {
                add("S", "K")
            }
            position += 2
        }

        private mutating func consumeT() {
            // French "tia" and "tion" say "sh"; so does "tch".
            if has(position, "TION", "TIA", "TCH") {
                add("X")
                position += 3
                return
            }
            if has(position, "TH", "TTH") {
                // "thomas" and "thames" keep a "t"; "th" otherwise is a "0" sound.
                add(has(position + 2, "OM", "AM") || has(0, "SCH") ? "T" : "0", "T")
                position += 2
                return
            }
            add("T")
            position += isAt(position + 1, "T") ? 2 : 1
        }

        private mutating func consumeW() {
            // "write" opens with a silent "w".
            if has(position, "WR") {
                add("R")
                position += 2
                return
            }
            if position == 0, isVowel(position + 1) || has(position, "WH") {
                // "wasserman" says "v" to a German ear, "wasa" says "w".
                add("A", isVowel(position + 1) ? "F" : nil)
                position += 2
                return
            }
            if (position == length - 1 && isVowel(position - 1))
                || has(position - 1, "EWSKI", "EWSKY", "OWSKI", "OWSKY") || has(0, "SCH")
            {
                // Polish "-owski" ends in an "f" sound.
                add("", "F")
                position += 1
                return
            }
            if has(position, "WICZ", "WITZ") {
                add("T", "S")
                position += 4
                return
            }
            position += 1
        }

        private mutating func consumeX() {
            // French "breaux" and "bordeaux" end in a silent "x".
            if !(position == length - 1
                && (has(position - 3, "IAU", "EAU") || has(position - 2, "AU", "OU")))
            {
                add("K", "S")
            }
            position += has(position + 1, "C", "X") ? 2 : 1
        }

        private mutating func consumeZ() {
            // Chinese "zhao" says "j".
            if isAt(position + 1, "H") {
                add("J")
                position += 2
                return
            }
            // Chinese "zhao" aside, "z" is "s", but a Slavic name may keep "ts".
            if has(position + 1, "ZO", "ZI", "ZA")
                || (isSlavoGermanic && position > 0 && !isAt(position - 1, "T"))
            {
                add("S", "T")
            } else {
                add("S")
            }
            position += isAt(position + 1, "Z") ? 2 : 1
        }

        // MARK: - Helpers

        /// Records a sound. One argument means both pronunciations share it.
        /// Two means the two pronunciations part company here, and an empty
        /// second means only the first has a sound.
        private mutating func add(_ forFirst: String, _ forSecond: String? = nil) {
            for byte in forFirst.utf8 {
                if firstSounds < DoubleMetaphone.maximumSounds {
                    firstValue = firstValue << 8 | UInt64(byte)
                    firstSounds += 1
                }
            }
            for byte in (forSecond ?? forFirst).utf8 {
                if secondSounds < DoubleMetaphone.maximumSounds {
                    secondValue = secondValue << 8 | UInt64(byte)
                    secondSounds += 1
                }
            }
        }

        /// Steps over a doubled letter, which is said once.
        private mutating func skipDouble(_ letter: String) {
            position += isAt(position + 1, letter) ? 2 : 1
        }

        private func at(_ index: Int) -> UInt8? {
            guard index >= 0, index < length else { return nil }
            return letters[index]
        }

        private func isVowel(_ index: Int) -> Bool {
            isAt(index, "AEIOUY")
        }

        /// Whether the letter at an index is one of those given. A letter off
        /// either end of the word is not one of them.
        private func isAt(_ index: Int, _ group: String) -> Bool {
            guard let letter = at(index) else { return false }
            return group.utf8.contains(letter)
        }

        /// Whether any of the letter runs begins exactly at `index`.
        private func has(_ index: Int, _ needles: String...) -> Bool {
            needles.contains { matches(index, $0) }
        }

        private func matches(_ index: Int, _ needle: String) -> Bool {
            guard index >= 0, index + needle.utf8.count <= length else { return false }
            var offset = 0
            for expected in needle.utf8 {
                if letters[index + offset] != expected { return false }
                offset += 1
            }
            return true
        }
    }
}
