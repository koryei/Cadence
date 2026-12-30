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
/// - A number next to "point" is part of a decimal, which is left alone.
/// - A number in front of an ordinal is part of "twenty first", a date, which
///   also uses words rather than figures here.
/// - A number followed by "oh" and another number is a time or a code read out
///   digit by digit, as in "ten oh five", where "10 oh five" would be half a
///   conversion.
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
                !isReadOutDigitByDigit(from: index, to: end, in: fragments)
            else {
                index = end
                continue
            }

            if let amount = writtenAmount(run.value, after: end, in: fragments) {
                replace(index..<amount.consumed, with: [amount.text], in: &fragments)
                index += 1
                continue
            }
            guard run.value >= smallestNumeral else {
                index = end
                continue
            }
            replace(index..<end, with: [render(run.value)], in: &fragments)
            index += 1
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
        /// The value of the last scale word, so that "hundred thousand" reads
        /// as one number and "thousand hundred" does not.
        var lastScale = 0
        var lastWasTens = false
        /// The last word was the "and" of "one hundred and five".
        var afterConjunction = false

        /// "five hundred" and "a hundred" are numbers; a bare "hundred" is not,
        /// and neither is "thousand thousand".
        func acceptsScale(_ scale: Int) -> Bool {
            length > 0 && scale > lastScale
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
            lastScale = 0
            lastWasTens = value >= 20 && value % 10 == 0
        }

        mutating func multiply(by scale: Int) {
            if scale == 100 {
                underThousand = max(underThousand, 1) * scale
            } else {
                total += max(underThousand, 1) * scale
                underThousand = 0
            }
            hasValue = true
            pendingArticle = false
            afterConjunction = false
            lastWasTens = false
            lastWasScale = true
            lastScale = scale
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

    /// The start of a number that ends at `end`, or nil when no number does.
    /// Used to withdraw "seven thousand" whole when someone corrects it.
    static func phraseEnding(at end: Int, in fragments: [Fragment]) -> Int? {
        guard end >= 0, end < fragments.count else { return nil }
        for start in max(0, end - 5)...end {
            if let run = read(from: start, in: fragments), start + run.length == end + 1 {
                return start
            }
        }
        return nil
    }

    /// The start of a figure that ends just before `cueStart`, such as "fifteen"
    /// in "fifteen dollars, wait no". The unit word is part of the figure, so
    /// the whole "fifteen dollars" is withdrawn and not just "dollars".
    ///
    /// Only figures count. "the red one" ends on a number word, but "one" here
    /// is a pronoun, and withdrawing it would leave "the red the blue one".
    static func figureEnding(before cueStart: Int, in fragments: [Fragment]) -> Int? {
        let last = cueStart - 1
        guard last >= 0, last < fragments.count else { return nil }
        if let start = phraseEnding(at: last, in: fragments), isFigure(start, endingAt: last + 1, in: fragments) {
            return start
        }
        guard last > 0, isUnitWord(fragments[last]),
            let start = phraseEnding(at: last - 1, in: fragments)
        else { return nil }
        return start
    }

    /// Whether a number that was said in words would have been written as a
    /// figure, which is the only reason to withdraw it whole.
    private static func isFigure(
        _ start: Int, endingAt end: Int, in fragments: [Fragment]
    ) -> Bool {
        guard let run = read(from: start, in: fragments), run.value >= smallestNumeral else {
            return false
        }
        return true
    }

    private static func isUnitWord(_ fragment: Fragment) -> Bool {
        let key = fragment.key
        return key == "percent" || key == "per" || key == "cent"
            || currencySymbols[key] != nil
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

    private static let currencySymbols: [String: String] = [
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
    ) -> (text: String, consumed: Int)? {
        guard end < fragments.count else { return nil }
        let unit = fragments[end].key

        if unit == "percent" { return (render(value) + "%", end + 1) }
        if unit == "per", end + 1 < fragments.count, fragments[end + 1].key == "cent" {
            return (render(value) + "%", end + 2)
        }
        if let symbol = currencySymbols[unit] {
            // "five dollars and fifty cents" is one amount, so it is written as
            // one: "$5.50". Leaving "five dollars and 50 cents" would be a
            // half-written sum.
            if let cents = cents(after: end, in: fragments) {
                let padded = cents.value < 10 ? "0\(cents.value)" : String(cents.value)
                return (symbol + render(value) + "." + padded, cents.consumed)
            }
            return (symbol + render(value), end + 1)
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

    /// Writes a value with thousands separators, the way US English does.
    static func render(_ value: Int) -> String {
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
