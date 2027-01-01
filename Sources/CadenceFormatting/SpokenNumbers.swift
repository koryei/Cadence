/// Writes the numbers people say the way people write them.
///
/// "twenty five" becomes "25", "four thousand" becomes "4,000", "thirty five
/// dollars" becomes "$35" and "fifteen percent" becomes "15%".
///
/// Most of the work is deciding when *not* to do it. A numeral where a word
/// belonged is the kind of error that makes someone stop trusting dictation:
/// "one of the best" must keep "one", and "twenty twenty" must stay a year
/// rather than become "20 20". Five guards carry that weight:
///
/// - Numbers below ten stay as words. That is ordinary prose style, and it also
///   removes most of the dangerous words: "one", "two" and "three" are pronouns
///   and figures of speech far more often than they are quantities.
/// - A number is only written when the words around it were all read. If a
///   number word is left over on either side, "nineteen eighty four" or
///   "twenty four seven", the whole phrase stays as it was said.
/// - A number next to "point" is part of a decimal, which is left to
///   `SpokenDecimals`, which runs first.
/// - A number in front of an ordinal is part of "twenty first", a date, which
///   also uses words rather than figures here.
/// - A number followed by "oh" and another number is a time or a code read out
///   digit by digit, as in "ten oh five", where "10 oh five" would be half a
///   conversion.
///
/// - A number that is only half of an expression keeps its words when the other
///   half would: "nine to twelve weeks", "twenty five and a half miles".
/// - "a hundred" and "a million" are figures of speech, as in "thanks a million",
///   unless a unit such as "dollars" follows.
/// - A sentence does not begin with a figure: "Twenty people came".
///
/// Money, percentages, dates and times are decided elsewhere and are always
/// written as figures, because there a numeral is what everyone expects.
enum SpokenNumbers {
    /// Below this, numerals look wrong in running prose, so the words stay.
    /// Money, percentages, dates and times are written as figures whatever
    /// their size, because "5%" and "$5" are how everyone writes them.
    private static let smallestNumeral = 10

    /// Reads every number in the text and writes the ones that are safe.
    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            // "a" and "an" begin "a hundred" and "a thousand" but count as
            // ordinary words everywhere else, so they are the one case the
            // number word answer does not cover.
            let key = fragments[index].key
            guard fragments[index].isNumberWord || key == "a" || key == "an",
                let run = read(from: index, in: fragments)
            else {
                index += 1
                continue
            }
            let end = index + run.length
            guard !touchesAnotherNumber(from: index, to: end, in: fragments),
                !isDecimal(from: index, to: end, in: fragments),
                !leadsIntoAnOrdinal(at: end, in: fragments),
                !isReadOutDigitByDigit(from: index, to: end, in: fragments),
                !leadsIntoAFraction(at: end, in: fragments),
                !isHalfOfARange(from: index, to: end, in: fragments)
            else {
                index = end
                continue
            }

            if let amount = writtenAmount(run.value, after: end, in: fragments) {
                replace(index..<amount.consumed, with: amount.pieces, in: &fragments)
                index += amount.pieces.count
                continue
            }
            guard run.value >= smallestNumeral || isMeasurement(run.value, at: end, in: fragments),
                key != "a", key != "an",
                !opensALongerSentence(from: index, to: end, in: fragments)
            else {
                index = end
                continue
            }
            let pieces = render(run.value)
            replace(index..<end, with: pieces, in: &fragments)
            index += pieces.count
        }
    }

    // MARK: - Reading the words

    private enum Kind {
        /// "one" to "ninety", and "zero".
        case small(Int)
        /// "hundred", "thousand", "million", "billion".
        case scale(Int)
        /// "a" in "a hundred".
        case article
        /// "and" in "one hundred and five".
        case conjunction
    }

    private static let kinds: [String: Kind] = [
        "zero": .small(0),
        "one": .small(1), "two": .small(2), "three": .small(3), "four": .small(4),
        "five": .small(5), "six": .small(6), "seven": .small(7), "eight": .small(8),
        "nine": .small(9), "ten": .small(10), "eleven": .small(11), "twelve": .small(12),
        "thirteen": .small(13), "fourteen": .small(14), "fifteen": .small(15),
        "sixteen": .small(16), "seventeen": .small(17), "eighteen": .small(18),
        "nineteen": .small(19), "twenty": .small(20), "thirty": .small(30),
        "forty": .small(40), "fifty": .small(50), "sixty": .small(60),
        "seventy": .small(70), "eighty": .small(80), "ninety": .small(90),
        "hundred": .scale(100), "thousand": .scale(1_000), "million": .scale(1_000_000),
        "billion": .scale(1_000_000_000),
        "a": .article, "an": .article, "and": .conjunction,
    ]

    /// Reads a number starting at `start`, such as "twenty five", "one hundred
    /// and five" or "four thousand". Returns its value and how many words it
    /// used, or nil when no number starts there.
    static func read(from start: Int, in fragments: [Fragment]) -> (value: Int, length: Int)? {
        var state = RunningTotal()
        var index = start

        scan: while index < fragments.count {
            guard let kind = kinds[fragments[index].key] else { break }
            switch kind {
            case .article:
                // Only "a hundred", "a thousand" and the like.
                guard state.length == 0, isScale(at: index + 1, in: fragments) else { break scan }
                state.pendingArticle = true
            case .conjunction:
                // "one hundred and five", "a thousand and one", never "five and
                // forty".
                guard state.hasValue,
                    state.underThousand >= 100 || state.lastWasScale,
                    isValue(at: index + 1, in: fragments)
                else { break scan }
                state.pendingArticle = false
                state.lastWasScale = false
                state.afterConjunction = true
            case .small(let value):
                guard state.accepts(value) else { break scan }
                state.add(value)
            case .scale(let value):
                guard state.acceptsScale(value) else { break scan }
                state.multiply(by: value)
            }
            state.length += 1
            index += 1
        }

        guard state.length > 0, state.hasValue else { return nil }
        return (state.total + state.underThousand, state.length)
    }

    private struct RunningTotal {
        /// Thousands, millions and above, which are complete.
        var total = 0
        /// The part under a thousand, still being built.
        var underThousand = 0
        var length = 0
        var hasValue = false
        var pendingArticle = false
        /// The last word was a scale, so "and" may follow it.
        var lastWasScale = false
        /// The last "thousand", "million" or "billion". The next one has to be
        /// smaller: "five thousand fifty thousand" is two numbers, not 55,000.
        var lastLargeScale = Int.max
        var lastWasTens = false
        /// The last word was the "and" of "one hundred and five".
        var afterConjunction = false

        /// "five hundred" and "a hundred" are numbers; a bare "hundred" is not,
        /// and neither is "one hundred two hundred".
        func acceptsScale(_ scale: Int) -> Bool {
            if pendingArticle { return true }
            if scale == 100 { return (1...99).contains(underThousand) }
            return underThousand > 0 && scale < lastLargeScale
        }

        func accepts(_ value: Int) -> Bool {
            if pendingArticle { return false }
            if afterConjunction { return true }
            if lastWasScale { return true }
            if length == 0 { return true }
            // "twenty five" joins, "one two" and "twelve five" do not.
            return lastWasTens && (1...9).contains(value)
        }

        mutating func add(_ value: Int) {
            underThousand += value
            hasValue = true
            pendingArticle = false
            afterConjunction = false
            lastWasScale = false
            lastWasTens = value >= 20 && value % 10 == 0
        }

        mutating func multiply(by scale: Int) {
            if scale == 100 {
                underThousand = max(underThousand, 1) * scale
            } else {
                total += max(underThousand, 1) * scale
                underThousand = 0
                lastLargeScale = scale
            }
            hasValue = true
            pendingArticle = false
            afterConjunction = false
            lastWasTens = false
            lastWasScale = true
        }
    }

    /// Whether this word is a number, in the sense of a quantity. "a" and "and"
    /// are part of some numbers but are ordinary words on their own, so they do
    /// not count here.
    static func isNumberWord(key: String) -> Bool {
        guard let kind = kinds[key] else { return false }
        if case .small = kind { return true }
        if case .scale = kind { return true }
        return false
    }

    static func isUnitWord(_ fragment: Fragment) -> Bool {
        ["percent", "am", "pm", "a.m", "p.m"].contains(fragment.key)
            || currencySymbols[fragment.key] != nil
    }

    /// Units whose numbers are written as figures even below ten, as in "5 km".
    private static let measureUnits: Set<String> = [
        "centimeters", "centimetres", "gigabytes", "gigahertz", "kilograms", "kilometers",
        "kilometres", "megabytes", "milliliters", "millilitres", "millimeters", "millimetres",
        "milliseconds", "terabytes",
    ]

    private static func isMeasurement(
        _ value: Int, at end: Int, in fragments: [Fragment]
    ) -> Bool {
        value >= 2 && end < fragments.count && fragments[end - 1].mark.isEmpty
            && measureUnits.contains(fragments[end].key)
    }

    /// "twenty five and a half": the half stays in words, so the rest does too.
    private static func leadsIntoAFraction(at end: Int, in fragments: [Fragment]) -> Bool {
        end + 2 < fragments.count && fragments[end].key == "and"
            && ["a", "one"].contains(fragments[end + 1].key)
            && ["half", "quarter", "third"].contains(fragments[end + 2].key)
    }

    /// Whether this is one side of "nine to twelve" or "ten or twenty dollars",
    /// where the two sides would not be written alike.
    private static func isHalfOfARange(
        from index: Int, to end: Int, in fragments: [Fragment]
    ) -> Bool {
        let links: Set = ["to", "or", "by", "through"]
        if index > 1, links.contains(fragments[index - 1].key), fragments[index - 2].isNumberWord,
            fragments[index - 2].mark.isEmpty
        {
            // Read first, so it would be a figure by now if it could be one.
            return true
        }
        guard end + 1 < fragments.count, links.contains(fragments[end].key),
            fragments[end - 1].mark.isEmpty, let other = read(from: end + 1, in: fragments)
        else { return false }
        let after = end + 1 + other.length
        return other.value < smallestNumeral
            || (after < fragments.count && isUnitWord(fragments[after]))
    }

    private static func opensALongerSentence(
        from index: Int, to end: Int, in fragments: [Fragment]
    ) -> Bool {
        guard end < fragments.count, fragments[end - 1].mark.isEmpty else { return false }
        return index == 0 || fragments[index - 1].endsSentence
            || fragments[index].spacing != .space
    }

    /// True when a number word was left over on either side of this one. The
    /// words then belong together more loosely than we can read them: "nineteen
    /// eighty four" is a year, and "fifty fifty" is neither number.
    private static func touchesAnotherNumber(
        from index: Int, to end: Int, in fragments: [Fragment]
    ) -> Bool {
        if index > 0 {
            if fragments[index - 1].isNumberWord { return true }
            if fragments[index - 1].key == "and", index > 1,
                fragments[index - 2].isNumberWord
            {
                return true
            }
        }
        guard end < fragments.count else { return false }
        if fragments[end].isNumberWord { return true }
        // "twenty and thirty" lists two numbers; "twenty and then" does not.
        return fragments[end].key == "and" && end + 1 < fragments.count
            && fragments[end + 1].isNumberWord
    }

    private static func isDecimal(from index: Int, to end: Int, in fragments: [Fragment]) -> Bool {
        if index > 0, fragments[index - 1].key == "point" { return true }
        return end < fragments.count && fragments[end].key == "point"
    }

    private static func leadsIntoAnOrdinal(at end: Int, in fragments: [Fragment]) -> Bool {
        end < fragments.count && SpokenDates.isOrdinalWord(fragments[end].key)
    }

    /// "ten oh five" is a time or a code read out digit by digit, and writing it
    /// "10 oh five" would be half a conversion.
    private static func isReadOutDigitByDigit(
        from index: Int, to end: Int, in fragments: [Fragment]
    ) -> Bool {
        end < fragments.count && fragments[end].key == "oh" && end + 1 < fragments.count
            && fragments[end + 1].isNumberWord
    }

    private static func isValue(at index: Int, in fragments: [Fragment]) -> Bool {
        guard index < fragments.count, let kind = kinds[fragments[index].key] else { return false }
        if case .small = kind { return true }
        return false
    }

    private static func isScale(at index: Int, in fragments: [Fragment]) -> Bool {
        guard index < fragments.count, let kind = kinds[fragments[index].key] else { return false }
        if case .scale = kind { return true }
        return false
    }

    // MARK: - Money and percentages

    static let currencySymbols: [String: String] = [
        "dollar": "$", "dollars": "$",
        "euro": "€", "euros": "€",
        "yen": "¥",
        // "pound" is left out on purpose: "five pounds" is far more often a
        // weight than money.
    ]

    /// The written form when a unit follows the number, such as "dollars" or
    /// "percent", plus how many words that unit took.
    private static func writtenAmount(
        _ value: Int, after end: Int, in fragments: [Fragment]
    ) -> (pieces: [String], consumed: Int)? {
        guard end < fragments.count else { return nil }
        let unit = fragments[end].key

        if unit == "percent" { return ([grouped(value) + "%"], end + 1) }
        if unit == "per", end + 1 < fragments.count, fragments[end + 1].key == "cent" {
            return ([grouped(value) + "%"], end + 2)
        }
        if let symbol = currencySymbols[unit] {
            // "five dollars and fifty cents" is one amount, so it is written as
            // one: "$5.50". Leaving "five dollars and 50 cents" would be a
            // half-written sum.
            if let cents = cents(after: end, in: fragments) {
                let padded = cents.value < 10 ? "0\(cents.value)" : String(cents.value)
                return ([symbol + grouped(value) + "." + padded], cents.consumed)
            }
            var pieces = value % 1_000_000 == 0 ? render(value) : [grouped(value)]
            pieces[0] = symbol + pieces[0]
            return (pieces, end + 1)
        }
        return nil
    }

    /// The cents of "five dollars and fifty cents", and how many words they took.
    private static func cents(
        after end: Int, in fragments: [Fragment]
    ) -> (value: Int, consumed: Int)? {
        guard end + 2 < fragments.count, fragments[end + 1].key == "and",
            let amount = read(from: end + 2, in: fragments), (1...99).contains(amount.value),
            end + 2 + amount.length < fragments.count,
            ["cent", "cents"].contains(fragments[end + 2 + amount.length].key)
        else { return nil }
        return (amount.value, end + 3 + amount.length)
    }

    // MARK: - Writing the figure

    /// The way people write a count: "4,000", but "10 million", and no comma in
    /// what may be a year, such as "2026".
    private static func render(_ value: Int) -> [String] {
        for (scale, name) in [(1_000_000_000, "billion"), (1_000_000, "million")]
        where value >= scale && value % scale == 0 {
            return [grouped(value / scale), name]
        }
        return [(2_001...2_099).contains(value) ? String(value) : grouped(value)]
    }

    /// Writes a value with thousands separators, the way US English does.
    static func grouped(_ value: Int) -> String {
        guard value >= 1000 else { return String(value) }
        var digits = Array(String(value))
        var groups: [String] = []
        while digits.count > 3 {
            groups.insert(String(digits.suffix(3)), at: 0)
            digits.removeLast(3)
        }
        groups.insert(String(digits), at: 0)
        return groups.joined(separator: ",")
    }

    /// Replaces a span with a figure, keeping the spacing in front of it and the
    /// punctuation that followed the last word, so that "March fifth." keeps its
    /// full stop.
    ///
    /// The pieces are kept apart rather than written as one string with spaces
    /// in it, so that "3:30 PM" is the same set of words however it arrived and
    /// the rules that run afterwards see it the same way twice.
    static func replace(
        _ range: Range<Int>, with pieces: [String], in fragments: inout [Fragment]
    ) {
        let spacing = fragments[range.lowerBound].spacing
        let mark = fragments[range.upperBound - 1].mark
        var replacement = pieces.map { Fragment($0) }
        replacement[0].spacing = spacing
        replacement[replacement.count - 1].text += mark
        fragments.replaceSubrange(range, with: replacement)
    }
}
