/// Writes large ordinals as figures where that is the habit: "twenty first
/// century" becomes "21st century".
///
/// "first" to "ninth" stay as words. A larger one is written only before a word
/// that is usually numbered, because "twenty first class seats" could be twenty
/// seats in first class.
enum SpokenOrdinals {
    private static let numberedThings: Set<String> = [
        "amendment", "anniversary", "annual", "birthday", "century", "edition", "floor", "grade",
    ]

    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            if mayBeAnOrdinal(fragments[index].key),
                let ordinal = SpokenDates.readOrdinal(from: index, in: fragments),
                ordinal.value >= 10,
                index == 0 || !fragments[index - 1].isNumberWord,
                // "twenty, first floor" is two things.
                ordinal.length == 1 || fragments[index].mark.isEmpty,
                isNumbered(at: index + ordinal.length, in: fragments)
            {
                SpokenNumbers.replace(
                    index..<(index + ordinal.length), with: [written(ordinal.value)],
                    in: &fragments)
            }
            index += 1
        }
    }

    /// A glance at the last letter, as in "tenth" or "twenty", which spares a
    /// lookup for most words.
    private static func mayBeAnOrdinal(_ key: String) -> Bool {
        guard let last = key.utf8.last else { return false }
        return last == UInt8(ascii: "h") || last == UInt8(ascii: "y")
            || last == UInt8(ascii: "t") || last == UInt8(ascii: "d")
    }

    /// Whether the words from `next` on show that an ordinal came before them.
    private static func isNumbered(at next: Int, in fragments: [Fragment]) -> Bool {
        guard next < fragments.count, fragments[next - 1].mark.isEmpty else { return false }
        if numberedThings.contains(fragments[next].key) { return true }
        // "the twentieth of March".
        return fragments[next].key == "of" && next + 1 < fragments.count
            && SpokenDates.isMonth(fragments[next + 1])
    }

    private static func written(_ value: Int) -> String {
        let suffix: String
        switch (value % 10, value % 100) {
        case (_, 11...13): suffix = "th"
        case (1, _): suffix = "st"
        case (2, _): suffix = "nd"
        case (3, _): suffix = "rd"
        default: suffix = "th"
        }
        return "\(value)\(suffix)"
    }
}
