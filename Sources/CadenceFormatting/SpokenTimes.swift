/// Writes times the way people write them: "three thirty PM" becomes "3:30 PM".
///
/// The "AM" or "PM" is required. Without it, "three thirty" could be a time, a
/// quantity or a page reference, and there is no rule that can tell them apart,
/// so the words are left exactly as they were said.
enum SpokenTimes {
    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            guard let time = readTime(at: index, in: fragments) else {
                index += 1
                continue
            }
            SpokenNumbers.replace(
                index..<(index + time.length), with: time.pieces, in: &fragments)
            index += 1
        }
    }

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
        if let read = SpokenNumbers.read(from: cursor, in: fragments), (10...59).contains(read.value)
        {
            minutes = read.value
            cursor += read.length
        }
        guard cursor < fragments.count, let suffix = meridiem(fragments[cursor]) else {
            return nil
        }
        // "Which one am I?"
        if fragments[cursor].key == "am", cursor + 1 < fragments.count,
            fragments[cursor + 1].key == "i"
        {
            return nil
        }

        let hourText = String(hour.value)
        let pieces: [String]
        if let minutes {
            pieces = [minutes < 10 ? "\(hourText):0\(minutes)" : "\(hourText):\(minutes)", suffix]
        } else {
            pieces = [hourText, suffix]
        }
        return (pieces, cursor + 1 - start)
    }

    private static func meridiem(_ fragment: Fragment) -> String? {
        switch fragment.key {
        case "am", "a.m": return "AM"
        case "pm", "p.m": return "PM"
        default: return nil
        }
    }
}
