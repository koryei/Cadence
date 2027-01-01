/// Applies corrections that swap one figure or day for another.
///
/// People correct a number with very short words: "from 10 to 20, no 25" or "at
/// 9, sorry, starting at 10". "No", "sorry" and "I mean" are far too ordinary for
/// `SelfCorrection` to trust. They are safe here only because both sides must
/// match: a figure for a figure or a day for a day, with the same words in front
/// of it and the same unit behind it.
///
/// The speech engine often hears the pause as the end of a sentence, as in "build
/// 4.2. Wait, no, 4.3", so unlike other corrections these may cross one.
///
/// "Not today, I mean tomorrow" explains rather than corrects, so nothing is
/// withdrawn from a sentence with a "not" in it.
enum FigureCorrection {
    static func apply(to fragments: inout [Fragment]) {
        var index = 1
        while index < fragments.count {
            if !replaceMatching(cueAt: index, in: &fragments) {
                replaceAmount(cueAt: index, in: &fragments)
            }
            index += 1
        }
    }

    // MARK: - "at 9, sorry, starting at 10"

    private struct Cue {
        let words: [String]
        /// "Wait, no" is said for little else. The others also begin ordinary
        /// sentences, so they need a pause after the new figure as well.
        var isCertain = false
        /// "Is it 5? No, 6." answers a question instead of correcting it.
        var canBeAnAnswer = false
    }

    /// Longer cues come first, so that "sorry, no" is not read as "sorry".
    private static let cues = [
        Cue(words: ["wait", "no"], isCertain: true),
        Cue(words: ["no", "wait"], isCertain: true),
        Cue(words: ["sorry", "no"], canBeAnAnswer: true),
        Cue(words: ["no", "sorry"], canBeAnAnswer: true),
        Cue(words: ["i", "mean"]),
        Cue(words: ["sorry"]),
        Cue(words: ["no"], canBeAnAnswer: true),
    ]

    /// How many words may be said again in front of the new figure, as in
    /// "starting at 9, sorry, starting at 10".
    private static let longestLeadIn = 3

    /// Returns whether a correction was found and applied.
    private static func replaceMatching(cueAt start: Int, in fragments: inout [Fragment]) -> Bool {
        guard let cue = cue(at: start, in: fragments) else { return false }
        let cueEnd = start + cue.words.count
        guard let (leadIn, new) = replacement(after: cueEnd, in: fragments) else { return false }
        let newIsSetOff = new.range.upperBound == fragments.count
            || !fragments[new.range.upperBound - 1].mark.isEmpty

        // "Do you want 10? No wait, 20." is still a question.
        let newLast = new.range.upperBound - 1
        let isQuestion = fragments[start - 1].mark == "?" && fragments[newLast].mark == "."

        // The old figure stands right before the cue, or has its unit in between.
        if let old = value(endingAt: start, in: fragments), old.kind == new.kind {
            // "I said 15, I mean 15!" insists on the same figure.
            guard !isRepeat(new, of: old, in: fragments) else { return false }
            // "There are ten. Wait, no two are alike" has a number word there.
            let isClear = newIsSetOff || (cue.isCertain && new.isWrittenInDigits)
            guard isClear,
                let from = leadInStart(leadIn, before: old, in: fragments)
            else { return false }
            if isQuestion { setMark("?", of: &fragments[newLast]) }
            withdraw(from..<cueEnd, in: &fragments)
            return true
        }
        guard let old = value(endingAt: start - 1, in: fragments), old.kind == new.kind,
            fragments[old.range.upperBound - 1].mark.isEmpty,
            // "He ran 5 miles. I mean 5, wow." insists too, with the unit in between.
            !isRepeat(new, of: old, in: fragments),
            let from = leadInStart(leadIn, before: old, in: fragments)
        else { return false }
        if newIsSetOff {
            if isQuestion { setMark("?", of: &fragments[newLast]) }
            // "10 AM. Sorry, 10:30." The unit was not taken back, so it stays.
            moveUnit(at: start - 1, after: newLast, in: &fragments)
            withdraw(from..<cueEnd, in: &fragments)
            return true
        }
        guard fragments[start - 1].key == fragments[new.range.upperBound].key else { return false }
        withdraw(from..<cueEnd, in: &fragments)
        return true
    }

    /// Whether two values say the same thing, written as "5" or as "five".
    private static func isRepeat(_ new: Value, of old: Value, in fragments: [Fragment]) -> Bool {
        meaning(of: new, in: fragments) == meaning(of: old, in: fragments)
    }

    private static func meaning(of value: Value, in fragments: [Fragment]) -> [String] {
        if value.kind == .number, !value.isWrittenInDigits,
            let spoken = SpokenNumbers.read(from: value.range.lowerBound, in: fragments)
        {
            return [String(spoken.value)]
        }
        return fragments[value.range].map { $0.key.filter { $0 != "," } }
    }

    private static func cue(at start: Int, in fragments: [Fragment]) -> Cue? {
        let pause = fragments[start - 1].mark
        guard [",", ".", "?"].contains(pause) else { return nil }
        for cue in cues {
            let end = start + cue.words.count
            guard end < fragments.count, isOneLine((start - 1)...end, in: fragments),
                cue.words.indices.allSatisfy({ fragments[start + $0].key == cue.words[$0] })
            else { continue }
            if cue.words == ["no"] {
                // "Opus 9, No. 2" is a number in a catalogue.
                guard pause == ",", fragments[start].text == "no" || fragments[start].text == "no,",
                    start < 2 || !catalogues.contains(fragments[start - 2].key),
                    !isListOfAnswers(around: start, in: fragments)
                else { return nil }
            }
            if cue.canBeAnAnswer, pause == "?" { return nil }
            return cue
        }
        return nil
    }

    private static let catalogues: Set<String> = ["opus", "op", "volume", "vol", "issue"]

    /// "No 5, no 6, no 7" and "yes to 10, no to 5" use "no" as an ordinary word,
    /// which another "yes" or "no" in the sentence shows.
    private static func isListOfAnswers(around no: Int, in fragments: [Fragment]) -> Bool {
        let before = fragments[sentenceStart(before: no, in: fragments)..<no]
        let after = fragments[(no + 1)...].prefix(longestLeadIn + 1)
        return before.contains { ["yes", "no"].contains($0.key) }
            || after.contains { $0.key == "no" }
    }

    /// The new figure, and how many words come before it.
    private static func replacement(
        after cueEnd: Int, in fragments: [Fragment]
    ) -> (leadIn: Range<Int>, value: Value)? {
        for length in 0...longestLeadIn {
            let start = cueEnd + length
            guard start < fragments.count, isOneLine(cueEnd...start, in: fragments) else {
                return nil
            }
            if let value = value(startingAt: start, in: fragments) {
                return (cueEnd..<start, value)
            }
            guard fragments[start].mark.isEmpty else { return nil }
        }
        return nil
    }

    /// Where the withdrawn words begin, or nil when the words said again in front
    /// of the new figure were not in front of the old one.
    private static func leadInStart(
        _ leadIn: Range<Int>, before old: Value, in fragments: [Fragment]
    ) -> Int? {
        let start = old.range.lowerBound - leadIn.count
        guard start >= 0, isOneLine(start...old.range.lowerBound, in: fragments),
            leadIn.indices.allSatisfy({
                fragments[start + $0 - leadIn.lowerBound].key == fragments[$0].key
            }),
            fragments[start..<old.range.lowerBound].allSatisfy({ $0.mark.isEmpty }),
            !isNegated(before: old.range.lowerBound, in: fragments)
        else { return nil }
        return start
    }

    // MARK: - "10 requests a minute. Make that 5."

    private static let amountCues = [
        ["actually", "make", "that"], ["actually", "make", "it"], ["make", "that"],
    ]

    /// How many words may stand between the old figure and the cue, such as
    /// "requests a minute".
    private static let longestUnit = 3

    /// Words that may follow the new figure without being a unit of its own.
    private static let links: Set<String> = [
        "per", "for", "in", "on", "at", "with", "from", "by", "and", "so", "because", "if",
    ]

    /// "The limit is 10. Make that 20." reports one figure and asks for another,
    /// so both must stay.
    private static let statements: Set<String> = [
        "is", "are", "was", "were", "has", "have", "had", "says", "said", "it's", "that's",
    ]

    /// Puts the new figure where the old one was: "Order 10 pizzas. Make that 12."
    private static func replaceAmount(cueAt start: Int, in fragments: inout [Fragment]) {
        guard [",", "."].contains(fragments[start - 1].mark),
            let words = amountCues.first(where: { words in
                start + words.count < fragments.count
                    && words.indices.allSatisfy { fragments[start + $0].key == words[$0] }
            })
        else { return }
        let cueEnd = start + words.count
        guard isOneLine((start - 1)...cueEnd, in: fragments),
            fragments[start..<(cueEnd - 1)].allSatisfy({ $0.mark.isEmpty || $0.mark == "," }),
            fragments[cueEnd - 1].mark.isEmpty,
            let new = value(startingAt: cueEnd, in: fragments), new.kind != .day
        else { return }

        let first = sentenceStart(before: start, in: fragments)
        let figures = (first..<start).filter { isNumber(fragments[$0]) }
        // With two figures in the sentence it is not clear which one is meant.
        guard let last = figures.last, let old = value(endingAt: last + 1, in: fragments),
            old.range.count == figures.count, old.kind == new.kind,
            last + 1 < start, start - last - 1 <= longestUnit,
            fragments[last..<(start - 1)].allSatisfy({ $0.mark.isEmpty }),
            isOneLine(first...start, in: fragments),
            !isNegated(before: last, in: fragments),
            !fragments[first..<last].contains(where: { statements.contains($0.key) })
        else { return }

        let newEnd = new.range.upperBound
        let endMark = fragments[newEnd - 1].mark
        if endMark.isEmpty, newEnd < fragments.count, !links.contains(fragments[newEnd].key) {
            // "10 minutes. Make that 5 hours." has a unit of its own.
            return
        }
        var figure = Array(fragments[new.range])
        figure[0].spacing = fragments[old.range.lowerBound].spacing
        setMark("", of: &figure[figure.count - 1])
        setMark(endMark, of: &fragments[start - 1])
        fragments.removeSubrange(start..<newEnd)
        fragments.replaceSubrange(old.range, with: figure)
    }

    // MARK: - Figures and days

    /// Two values can only stand in for each other when they are of one kind:
    /// "$15, no 20" does not say whether 20 is still money.
    private enum Kind: Equatable {
        case number
        case ordinal
        case percentage
        case money(Character)
        case day
    }

    private struct Value {
        let range: Range<Int>
        let kind: Kind
        var isWrittenInDigits = false
    }

    private static func value(startingAt start: Int, in fragments: [Fragment]) -> Value? {
        guard start < fragments.count else { return nil }
        if let kind = kindOfFigure(fragments[start]) {
            return Value(range: start..<(start + 1), kind: kind, isWrittenInDigits: true)
        }
        if let dayEnd = endOfDay(from: start, in: fragments) {
            return Value(range: start..<dayEnd, kind: .day)
        }
        // "One" is a pronoun more often than a number: "sorry, one of them".
        guard fragments[start].key != "one",
            let number = SpokenNumbers.read(from: start, in: fragments),
            fragments[start].isNumberWord,
            fragments[start..<(start + number.length - 1)].allSatisfy({ $0.mark.isEmpty })
        else { return nil }
        return Value(range: start..<(start + number.length), kind: .number)
    }

    private static func value(endingAt end: Int, in fragments: [Fragment]) -> Value? {
        guard end > 0 else { return nil }
        // The longest reading wins, so that "twenty five" is not read as "five".
        let longestValue = 6
        return (max(end - longestValue, 0)..<end).lazy
            .compactMap { value(startingAt: $0, in: fragments) }
            .first { $0.range.upperBound == end }
    }

    private static func kindOfFigure(_ fragment: Fragment) -> Kind? {
        guard fragment.openingMark.isEmpty else { return nil }
        var digits = fragment.stem
        var kind = Kind.number
        if let symbol = digits.first, "$€¥£".contains(symbol) {
            kind = .money(symbol)
            digits = digits.dropFirst()
        } else if digits.last == "%" {
            kind = .percentage
            digits = digits.dropLast()
        } else if ["st", "nd", "rd", "th"].contains(where: { digits.hasSuffix($0) }) {
            kind = .ordinal
            digits = digits.dropLast(2)
        }
        guard let first = digits.utf8.first, isDigit(first),
            digits.utf8.allSatisfy({ isDigit($0) || ",.:".utf8.contains($0) })
        else { return nil }
        return kind
    }

    private static func isDigit(_ byte: UInt8) -> Bool { (48...57).contains(byte) }

    private static func isNumber(_ fragment: Fragment) -> Bool {
        fragment.isNumberWord || fragment.stem.utf8.first.map(isDigit) == true
            || kindOfFigure(fragment) != nil
    }

    private static let weekdays: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
    private static let nearDays: Set<String> = ["today", "tonight", "tomorrow"]
    private static let partsOfDay: Set<String> = ["morning", "afternoon", "evening", "night"]

    /// "Tuesday", "tonight" or "tomorrow morning".
    private static func endOfDay(from start: Int, in fragments: [Fragment]) -> Int? {
        let key = fragments[start].key
        guard weekdays.contains(key) || nearDays.contains(key) else { return nil }
        let hasPart = fragments[start].mark.isEmpty && start + 1 < fragments.count
            && partsOfDay.contains(fragments[start + 1].key)
        return start + (hasPart ? 2 : 1)
    }

    // MARK: - Reading and changing the text

    private static func sentenceStart(before index: Int, in fragments: [Fragment]) -> Int {
        var start = index - 1
        while start > 0, !fragments[start - 1].endsSentence { start -= 1 }
        return start
    }

    private static func isNegated(before index: Int, in fragments: [Fragment]) -> Bool {
        fragments[sentenceStart(before: index + 1, in: fragments)..<index].contains {
            ["not", "never", "cannot"].contains($0.key) || $0.key.hasSuffix("n't")
                || $0.key.hasSuffix("n’t")
        }
    }

    /// A line break the person asked for is never crossed.
    private static func isOneLine(_ range: ClosedRange<Int>, in fragments: [Fragment]) -> Bool {
        fragments[range].dropFirst().allSatisfy { $0.spacing == .space }
    }

    private static func setMark(_ mark: String, of fragment: inout Fragment) {
        fragment.text = fragment.openingMark + fragment.stem + mark
    }

    /// Copies the unit behind the new figure, which hands over its punctuation.
    private static func moveUnit(
        at unit: Int, after figure: Int, in fragments: inout [Fragment]
    ) {
        var moved = fragments[unit]
        setMark(fragments[figure].mark, of: &moved)
        moved.spacing = .space
        setMark("", of: &fragments[figure])
        fragments.insert(moved, at: figure + 1)
    }

    /// Removes the old words and the cue. What follows takes their place.
    private static func withdraw(_ range: Range<Int>, in fragments: inout [Fragment]) {
        fragments[range.upperBound].spacing = fragments[range.lowerBound].spacing
        fragments.removeSubrange(range)
    }
}
