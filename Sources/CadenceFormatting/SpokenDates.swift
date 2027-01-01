/// Writes dates the way people write them: "March fifth" becomes "March 5".
///
/// Only one shape is recognised, a month followed by a day, because it is the
/// only one that can be read without changing the words around it. "the fifth
/// of March" would have to be rearranged, so it is left alone.
///
/// The month must be written with a capital. English always capitalises months,
/// so a capital is the difference between a date and ordinary words: "we may
/// first try" and "we march first thing" are not dates.
enum SpokenDates {
    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index + 1 < fragments.count {
            guard isMonth(fragments[index]) else {
                index += 1
                continue
            }
            var dayStart = index + 1
            if fragments[dayStart].key == "the", dayStart + 1 < fragments.count {
                dayStart += 1
            }
            guard let day = readOrdinal(from: dayStart, in: fragments), day.value <= 31 else {
                index += 1
                continue
            }
            // "May third parties use this?" is not about the third of May.
            let isAlsoAVerb = ["may", "march"].contains(fragments[index].key)
            let opensSentence = index == 0 || fragments[index - 1].endsSentence
            let dayEnd = dayStart + day.length
            if isAlsoAVerb, opensSentence, dayEnd < fragments.count,
                fragments[dayEnd - 1].mark.isEmpty,
                !FormatterVocabulary.followsADate.contains(fragments[dayEnd].key)
            {
                index = dayEnd
                continue
            }
            // "March the fifth" loses its "the" along with the word "fifth".
            SpokenNumbers.replace(
                (index + 1)..<(dayStart + day.length), with: [String(day.value)], in: &fragments)
            index = dayStart + 1
        }
    }

    private static let months: Set<String> = [
        "january", "february", "march", "april", "may", "june", "july", "august",
        "september", "october", "november", "december",
    ]

    static func isMonth(_ fragment: Fragment) -> Bool {
        // Every month is written with a capital, so a lowercase word cannot be
        // one and need not be looked up.
        guard let first = fragment.stem.utf8.first, first >= 65, first <= 90 else { return false }
        return months.contains(fragment.key)
    }

    // MARK: - Days

    private static let ordinals: [String: Int] = [
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6,
        "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10, "eleventh": 11,
        "twelfth": 12, "thirteenth": 13, "fourteenth": 14, "fifteenth": 15,
        "sixteenth": 16, "seventeenth": 17, "eighteenth": 18, "nineteenth": 19,
        "twentieth": 20, "thirtieth": 30, "fortieth": 40, "fiftieth": 50, "sixtieth": 60,
        "seventieth": 70, "eightieth": 80, "ninetieth": 90,
    ]

    /// The tens that can be followed by an ordinary ordinal, as in "twenty first".
    private static let ordinalTens: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70,
        "eighty": 80, "ninety": 90,
    ]

    static func isOrdinalWord(_ key: String) -> Bool {
        ordinals[key] != nil || ordinalTens[key] != nil
    }

    static func readOrdinal(
        from start: Int, in fragments: [Fragment]
    ) -> (value: Int, length: Int)? {
        guard start < fragments.count else { return nil }
        let key = fragments[start].key
        if let value = ordinals[key] { return (value, 1) }
        guard let tens = ordinalTens[key], start + 1 < fragments.count,
            let unit = ordinals[fragments[start + 1].key], (1...9).contains(unit)
        else { return nil }
        return (tens + unit, 2)
    }
}
