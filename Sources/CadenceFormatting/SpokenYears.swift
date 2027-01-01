/// Writes a year said as two numbers, where the words before it show that it is
/// one: "March 5 twenty twenty six" becomes "March 5, 2026" and "since nineteen
/// ninety nine" becomes "since 1999".
///
/// "nineteen eighty four was a good year" has no such sign, so it stays.
enum SpokenYears {
    static func apply(to fragments: inout [Fragment]) {
        var index = 1
        while index + 1 < fragments.count {
            if let year = read(at: index, in: fragments), introducesAYear(at: index, in: fragments) {
                let followsADay = isDay(at: index - 1, in: fragments)
                SpokenNumbers.replace(
                    index..<(index + year.length), with: [String(year.value)], in: &fragments)
                if followsADay, fragments[index - 1].mark.isEmpty {
                    fragments[index - 1].text += ","
                }
            }
            index += 1
        }
    }

    private static func read(
        at start: Int, in fragments: [Fragment]
    ) -> (value: Int, length: Int)? {
        guard fragments[start].isNumberWord, fragments[start + 1].isNumberWord,
            ["nineteen", "twenty"].contains(fragments[start].key), fragments[start].mark.isEmpty,
            let rest = SpokenNumbers.read(from: start + 1, in: fragments),
            (10...99).contains(rest.value)
        else { return nil }
        let end = start + 1 + rest.length
        // Anything counted afterwards means this was never a year: "in twenty
        // fifteen minute blocks".
        guard end == fragments.count || !fragments[end - 1].mark.isEmpty
            || mayFollowAYear.contains(fragments[end].key)
        else { return nil }
        let century = fragments[start].key == "nineteen" ? 1900 : 2000
        return (century + rest.value, end - start)
    }

    private static let mayFollowAYear: Set<String> = [
        "a", "and", "at", "but", "for", "i", "in", "is", "it", "or", "so", "the", "to", "was",
        "we", "when", "with",
    ]

    private static func introducesAYear(at start: Int, in fragments: [Fragment]) -> Bool {
        let before = fragments[start - 1]
        if ["in", "since"].contains(before.key) { return before.mark.isEmpty }
        return SpokenDates.isMonth(before) && before.mark.isEmpty || isDay(at: start - 1, in: fragments)
    }

    /// The "5" of "March 5".
    private static func isDay(at index: Int, in fragments: [Fragment]) -> Bool {
        guard index >= 1, SpokenDates.isMonth(fragments[index - 1]),
            let day = Int(fragments[index].stem.prefix { $0.isNumber })
        else { return false }
        return (1...31).contains(day)
    }
}
