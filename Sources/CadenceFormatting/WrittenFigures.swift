/// Finishes the figures the speech engine writes by itself.
///
/// The engine often writes a number as digits but leaves the rest half done:
/// "20 dollars", "$2500", or a code read out one digit at a time, "4 0 7 1".
/// `SpokenNumbers` only reads number words, so these are handled here.
enum WrittenFigures {
    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            joinDigits(at: index, in: &fragments)
            joinDecimal(at: index, in: &fragments)
            writeSum(at: index, in: &fragments)
            writeUnit(after: index, in: &fragments)
            groupMoney(at: index, in: &fragments)
            index += 1
        }
    }

    // MARK: - Codes read out digit by digit

    /// Words that say the digits after them name one thing.
    private static let codeNames: Set<String> = [
        "account", "code", "confirmation", "extension", "number", "passcode", "pin", "ticket",
        "zip",
    ]

    /// Shorter runs are too likely to be separate numbers, as in "rows 3 4 5".
    private static let fewestDigits = 4

    /// "account 4 0 7 1" and "number 4-0-7-1" become "4071". Without a word such
    /// as "account" in front, the digits stay apart.
    private static func joinDigits(at start: Int, in fragments: inout [Fragment]) {
        guard isNamed(at: start, in: fragments) else { return }
        var end = start
        var digits = ""
        let hyphenated = fragments[start].stem.split(
            separator: "-", omittingEmptySubsequences: false)
        if hyphenated.count >= fewestDigits, hyphenated.allSatisfy(isSingleDigit) {
            digits = hyphenated.joined()
            end = start + 1
        } else {
            while end < fragments.count, isSingleDigit(fragments[end].stem),
                end == start || fragments[end].spacing == .space
            {
                digits += fragments[end].stem
                end += 1
                // A mark between digits means they were not one code.
                if !fragments[end - 1].mark.isEmpty { break }
            }
        }
        guard digits.count >= fewestDigits, !isCounting(digits),
            // "4 0 7 12" is not a run of single digits, so none of it is joined.
            end == fragments.count || !fragments[end - 1].mark.isEmpty
                || !startsWithDigit(fragments[end])
        else { return }
        let joined = fragments[start].openingMark + digits + fragments[end - 1].mark
        fragments[start].text = joined
        fragments.removeSubrange((start + 1)..<end)
    }

    /// Whether one of the three words before these digits says they are a code.
    private static func isNamed(at start: Int, in fragments: [Fragment]) -> Bool {
        guard startsWithDigit(fragments[start]) else { return false }
        for index in stride(from: start - 1, through: max(start - 3, 0), by: -1) {
            let fragment = fragments[index]
            if fragment.endsSentence || startsWithDigit(fragment) { return false }
            if codeNames.contains(fragment.key) { return true }
        }
        return false
    }

    /// "1 2 3 4" is someone counting.
    private static func isCounting(_ digits: String) -> Bool {
        zip(digits.utf8, digits.utf8.dropFirst()).allSatisfy { $1 == $0 + 1 }
    }

    private static func isSingleDigit(_ text: Substring) -> Bool {
        text.utf8.count == 1 && startsWithDigit(text)
    }

    private static func startsWithDigit(_ fragment: Fragment) -> Bool {
        startsWithDigit(fragment.stem)
    }

    private static func startsWithDigit(_ text: Substring) -> Bool {
        text.utf8.first.map { (48...57).contains($0) } ?? false
    }

    // MARK: - Decimals and sums

    /// "2 point 5" becomes "2.5".
    private static func joinDecimal(at index: Int, in fragments: inout [Fragment]) {
        guard index + 2 < fragments.count, fragments[index + 1].key == "point",
            fragments[index].mark.isEmpty, fragments[index + 1].mark.isEmpty,
            isDigits(fragments[index].stem), isDigits(fragments[index + 2].stem),
            // "point 2 point 5" numbers the points, and "1 point 2 of them" may too.
            index == 0 || fragments[index - 1].key != "point",
            fragments[index].stem != "1"
        else { return }
        let text = fragments[index].openingMark + String(fragments[index].stem) + "."
            + String(fragments[index + 2].stem) + fragments[index + 2].mark
        fragments[index].text = text
        fragments.removeSubrange((index + 1)...(index + 2))
    }

    /// "5 million dollars" becomes "$5 million", and "20 dollars and 50 cents"
    /// becomes "$20.50".
    private static func writeSum(at index: Int, in fragments: inout [Fragment]) {
        let figure = fragments[index]
        guard index + 2 < fragments.count, figure.mark.isEmpty, isAmount(figure.stem),
            fragments[index + 1].mark.isEmpty, !isEndOfARange(index, in: fragments)
        else { return }
        let next = fragments[index + 1].key
        if ["million", "billion", "trillion"].contains(next),
            let symbol = SpokenNumbers.currencySymbols[fragments[index + 2].key],
            fragments[index + 2].stem.first?.isUppercase == false
        {
            let mark = fragments[index + 2].mark
            fragments[index].text = figure.openingMark + symbol + figure.stem
            fragments[index + 1].text += mark
            fragments.remove(at: index + 2)
        } else if let symbol = SpokenNumbers.currencySymbols[next], symbol != "¥",
            isDigits(figure.stem), index + 4 < fragments.count,
            fragments[index + 2].key == "and", fragments[index + 2].mark.isEmpty,
            fragments[index + 3].mark.isEmpty, isDigits(fragments[index + 3].stem),
            let cents = Int(fragments[index + 3].stem), (1...99).contains(cents),
            ["cent", "cents"].contains(fragments[index + 4].key)
        {
            let padded = cents < 10 ? "0\(cents)" : String(cents)
            let text = figure.openingMark + symbol + grouped(figure.stem) + "." + padded
                + fragments[index + 4].mark
            fragments[index].text = text
            fragments.removeSubrange((index + 1)...(index + 4))
        }
    }

    private static func isDigits(_ text: Substring) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    // MARK: - Percentages and money

    /// "8 percent" becomes "8%" and "20 dollars" becomes "$20", the same as when
    /// the number was said in words.
    private static func writeUnit(after index: Int, in fragments: inout [Fragment]) {
        let figure = fragments[index]
        guard index + 1 < fragments.count, figure.mark.isEmpty, isAmount(figure.stem),
            !isEndOfARange(index, in: fragments)
        else { return }
        var last = index + 1
        let written: String
        let unit = fragments[last].key
        if unit == "percent" {
            written = figure.stem + "%"
        } else if unit == "per", last + 1 < fragments.count, fragments[last + 1].key == "cent" {
            written = figure.stem + "%"
            last += 1
        } else if let symbol = SpokenNumbers.currencySymbols[unit],
            // "10 Dollar Store" is a name.
            fragments[last].stem.first?.isUppercase == false,
            !isAYear(at: index, in: fragments), !hasMoreOfTheSum(after: last, in: fragments)
        {
            written = symbol + grouped(figure.stem)
        } else {
            return
        }
        let text = figure.openingMark + written + fragments[last].mark
        fragments[index].text = text
        fragments.removeSubrange((index + 1)...last)
    }

    /// "$2500" is written "$2,500".
    private static func groupMoney(at index: Int, in fragments: inout [Fragment]) {
        let fragment = fragments[index]
        guard let symbol = fragment.stem.first, "$€¥£".contains(symbol) else { return }
        let amount = fragment.stem.dropFirst()
        // A leading zero means a code, and would be lost.
        guard isAmount(amount), amount.first != "0" else { return }
        let text = fragment.openingMark + String(symbol) + grouped(amount) + fragment.mark
        fragments[index].text = text
    }

    /// Digits, with or without thousands separators and a decimal part.
    private static func isAmount(_ text: Substring) -> Bool {
        startsWithDigit(text) && (text.utf8.last.map { (48...57).contains($0) } ?? false)
            && text.utf8.allSatisfy { (48...57).contains($0) || $0 == 44 || $0 == 46 }
            && text.utf8.filter { $0 == 46 }.count <= 1
    }

    /// Adds thousands separators to the whole part, keeping any decimals.
    private static func grouped(_ amount: Substring) -> String {
        let whole = amount.prefix { $0 != "." }
        // Separators that are already there are kept as written.
        guard !whole.contains(","), let value = Int(whole) else { return String(amount) }
        return SpokenNumbers.grouped(value) + amount.dropFirst(whole.count)
    }

    /// "5 to 10 dollars": writing only the second half as money would look wrong,
    /// so both stay as they are, as they do when said in words.
    private static func isEndOfARange(_ index: Int, in fragments: [Fragment]) -> Bool {
        index >= 2 && ["to", "or", "and", "by", "through"].contains(fragments[index - 1].key)
            && startsWithDigit(fragments[index - 2])
    }

    /// "in 2020 dollars" is about the value of money in a year, not a price.
    private static func isAYear(at index: Int, in fragments: [Fragment]) -> Bool {
        guard index >= 1, fragments[index - 1].key == "in", fragments[index].stem.utf8.count == 4,
            let value = Int(fragments[index].stem)
        else { return false }
        return (1900...2100).contains(value)
    }

    /// "20 dollars and 50 cents" and "20 dollars 50" are one sum, so writing half
    /// of it would be worse than leaving it.
    private static func hasMoreOfTheSum(after unit: Int, in fragments: [Fragment]) -> Bool {
        guard fragments[unit].mark.isEmpty, unit + 1 < fragments.count else { return false }
        if startsWithDigit(fragments[unit + 1]) { return true }
        return unit + 3 < fragments.count && fragments[unit + 1].key == "and"
            && ["cent", "cents"].contains(fragments[unit + 3].key)
    }
}
