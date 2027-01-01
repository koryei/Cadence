/// Writes times the way people write them: "three thirty PM" becomes "3:30 PM".
///
/// The "AM" or "PM" is required. Without it, "three thirty" could be a time, a
/// quantity or a page reference, and there is no rule that can tell them apart,
/// so the words are left exactly as they were said.
///
/// The speech engine also writes times as figures of its own, such as "9am" or
/// "6.30pm", which become "9 AM" and "6:30 PM". "9 a.m." is already good
/// writing and stays as it is.
enum SpokenTimes {
    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            joinWrittenMinutes(at: index, in: &fragments)
            tidyWrittenTime(at: index, in: &fragments)
            guard let time = readTime(at: index, in: fragments) else {
                index += 1
                continue
            }
            dropAbbreviationDot(at: index + time.length - 1, in: &fragments)
            SpokenNumbers.replace(
                index..<(index + time.length), with: time.pieces, in: &fragments)
            index += 1
        }
    }

    // MARK: - Times written as figures

    private static func tidyWrittenTime(at index: Int, in fragments: inout [Fragment]) {
        let fragment = fragments[index]
        let key = fragment.key
        // "9am" and "6.30pm", written as one word.
        if key.hasSuffix("am") || key.hasSuffix("pm"), let time = clockTime(key.dropLast(2)) {
            var suffix = Fragment(key.hasSuffix("am") ? "AM" : "PM")
            suffix.text += fragment.mark
            fragments[index].text = fragment.openingMark + time
            fragments.insert(suffix, at: index + 1)
            return
        }
        // "6.30 pm": only the dot needs to change before the suffix is read as
        // part of a time.
        guard fragment.mark.isEmpty, index + 1 < fragments.count,
            ["am", "pm"].contains(fragments[index + 1].key), key.contains("."),
            let time = clockTime(key[...]), !isQuestion(at: index + 1, in: fragments)
        else { return }
        fragments[index].text = fragment.openingMark + time
        fragments[index + 1].text =
            fragments[index + 1].key.uppercased() + fragments[index + 1].mark
    }

    /// "3 30 PM" is "3:30 PM" with its colon missing.
    private static func joinWrittenMinutes(at index: Int, in fragments: inout [Fragment]) {
        guard index + 2 < fragments.count, fragments[index].mark.isEmpty,
            fragments[index + 1].mark.isEmpty, meridiem(fragments[index + 2]) != nil,
            let hour = clockTime(fragments[index].stem), !hour.contains(":"),
            fragments[index + 1].stem.utf8.count == 2,
            let time = clockTime("\(hour):\(fragments[index + 1].stem)"[...]),
            !isQuestion(at: index + 2, in: fragments)
        else { return }
        fragments[index].text = fragments[index].openingMark + time
        fragments.remove(at: index + 1)
    }

    /// "9", "6.30" or "6:30" as a time on a twelve hour clock, or nil.
    private static func clockTime(_ text: Substring) -> String? {
        let parts = text.split(
            omittingEmptySubsequences: false, whereSeparator: { $0 == "." || $0 == ":" })
        guard parts.count <= 2, parts.allSatisfy({ $0.utf8.allSatisfy(isDigit) }),
            let hour = Int(parts[0]), (1...12).contains(hour)
        else { return nil }
        guard parts.count == 2 else { return String(hour) }
        guard parts[1].count == 2, let minutes = Int(parts[1]), minutes < 60 else { return nil }
        return "\(hour):\(parts[1])"
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        (48...57).contains(byte)
    }

    // MARK: - Times said as words

    private static func readTime(
        at start: Int, in fragments: [Fragment]
    ) -> (pieces: [String], length: Int)? {
        guard fragments[start].isNumberWord else { return nil }
        // "one hundred three PM" is not a time, so a number word in front means
        // this is part of something else.
        if start > 0, fragments[start - 1].isNumberWord { return nil }
        guard let hour = SpokenNumbers.read(from: start, in: fragments),
            hour.length == 1, (1...12).contains(hour.value)
        else { return nil }

        var cursor = start + 1
        var minutes: Int?
        if cursor + 1 < fragments.count, fragments[cursor].key == "oh",
            let read = SpokenNumbers.read(from: cursor + 1, in: fragments), read.length == 1,
            (1...9).contains(read.value)
        {
            // "three oh five PM"
            minutes = read.value
            cursor += 2
        } else if let read = SpokenNumbers.read(from: cursor, in: fragments),
            (10...59).contains(read.value)
        {
            minutes = read.value
            cursor += read.length
        }
        guard cursor < fragments.count, let suffix = meridiem(fragments[cursor]) else {
            return nil
        }
        if isQuestion(at: cursor, in: fragments) { return nil }

        let hourText = String(hour.value)
        let pieces: [String]
        if let minutes {
            pieces = [minutes < 10 ? "\(hourText):0\(minutes)" : "\(hourText):\(minutes)", suffix]
        } else {
            pieces = [hourText, suffix]
        }
        return (pieces, cursor + 1 - start)
    }

    /// The last dot of "p.m." belongs to the abbreviation, which "PM" no longer
    /// has. Left behind, it would end the sentence in "three p.m. on Friday". A
    /// lowercase word after it shows that the sentence goes on. Before a capital
    /// letter the dot stays, because it may well be a full stop.
    private static func dropAbbreviationDot(at index: Int, in fragments: inout [Fragment]) {
        guard ["a.m", "p.m"].contains(fragments[index].key), fragments[index].mark == ".",
            index + 1 < fragments.count, fragments[index + 1].stem.first?.isLowercase == true
        else { return }
        fragments[index].text.removeLast()
    }

    /// "Which one am I?"
    private static func isQuestion(at index: Int, in fragments: [Fragment]) -> Bool {
        fragments[index].key == "am" && index + 1 < fragments.count
            && fragments[index + 1].key == "i"
    }

    private static func meridiem(_ fragment: Fragment) -> String? {
        switch fragment.key {
        case "am", "a.m": return "AM"
        case "pm", "p.m": return "PM"
        default: return nil
        }
    }
}
