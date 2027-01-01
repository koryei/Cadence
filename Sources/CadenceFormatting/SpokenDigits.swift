/// Writes a phone number or code read out one digit at a time: "my number is
/// five five five oh one four two" becomes "my number is 555-0142".
///
/// Digit words are only joined when a word just before them says what they are,
/// such as "code" or "phone". Without one, someone may be counting.
enum SpokenDigits {
    private static let digits: [String: Character] = [
        "zero": "0", "oh": "0", "one": "1", "two": "2", "three": "3", "four": "4",
        "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9",
    ]

    private static let codeNames: Set<String> = [
        "code", "extension", "passcode", "pin",
    ]

    private static let phoneNames: Set<String> = ["call", "cell", "mobile", "phone", "telephone"]

    /// Shorter runs are too likely to be separate numbers.
    private static let fewestDigits = 4

    static func value(of key: String) -> Character? {
        digits[key]
    }

    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            join(at: index, in: &fragments)
            index += 1
        }
    }

    private static func join(at start: Int, in fragments: inout [Fragment]) {
        // Every digit but "oh" is a number word, which is already known, so most
        // words are passed over without a lookup.
        guard fragments[start].isNumberWord || fragments[start].key == "oh",
            digits[fragments[start].key] != nil
        else { return }
        var end = start
        var run = ""
        while end < fragments.count, let digit = digits[fragments[end].key] {
            run.append(digit)
            end += 1
            // A mark between digits means they were not one number.
            if !fragments[end - 1].mark.isEmpty { break }
        }
        guard run.count >= fewestDigits, !isCounting(run),
            // "four oh seven twelve" is not a run of single digits.
            end == fragments.count || !fragments[end - 1].mark.isEmpty
                || !fragments[end].isNumberWord,
            !endsInAPronoun(before: end, in: fragments),
            let isPhone = naming(before: start, in: fragments)
        else { return }
        SpokenNumbers.replace(
            start..<end, with: [isPhone ? hyphenated(run) : run], in: &fragments)
    }

    /// "nine one one one of them" ends in "one of them", not in a digit.
    private static func endsInAPronoun(before end: Int, in fragments: [Fragment]) -> Bool {
        end < fragments.count && fragments[end - 1].key == "one" && fragments[end - 1].mark.isEmpty
            && fragments[end].key == "of"
    }

    /// Whether the few words before say these digits are a phone number (true)
    /// or a code (false). Nil when they say neither.
    private static func naming(before start: Int, in fragments: [Fragment]) -> Bool? {
        var saysNumber = false
        for index in stride(from: start - 1, through: max(start - 4, 0), by: -1) {
            let fragment = fragments[index]
            if fragment.endsSentence || fragment.isNumberWord { break }
            if phoneNames.contains(fragment.key) { return true }
            if codeNames.contains(fragment.key) { return false }
            if fragment.key == "number" { saysNumber = true }
        }
        return saysNumber ? false : nil
    }

    /// The usual way to write a North American phone number. Other lengths are
    /// left unbroken rather than guessed at.
    private static func hyphenated(_ run: String) -> String {
        switch run.count {
        case 7: return "\(run.prefix(3))-\(run.suffix(4))"
        case 10: return "\(run.prefix(3))-\(run.dropFirst(3).prefix(3))-\(run.suffix(4))"
        default: return run
        }
    }

    /// "one two three four" is someone counting.
    private static func isCounting(_ run: String) -> Bool {
        zip(run.utf8, run.utf8.dropFirst()).allSatisfy { $1 == $0 + 1 }
    }
}
