/// Writes a list that was counted out loud as a list.
///
/// "I need three things. Number one, milk, number two, eggs" becomes
///
///     I need three things:
///     1. Milk
///     2. Eggs
///
/// People also count in ordinary prose: "First, thank you all for coming." So a
/// list is only written when nothing speaks against it:
///
/// - The count starts at one, goes on without a gap, and every number stands
///   between two pauses. "We're number one" is not a count.
/// - "First, … second, …" needs a third item, or words such as "two things" in
///   front, because it is how speeches and arguments are built too.
/// - Every item is one short sentence. Longer ones are paragraphs, not items.
///
/// Otherwise the words stay as they were said. The only words that ever go are the
/// numbers themselves, which are written as figures, and the "and" before one.
enum SpokenLists {
    private static let longestItem = 15

    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            guard let list = list(startingAt: index, in: fragments) else {
                index += 1
                continue
            }
            index = write(list, in: &fragments)
        }
    }

    // MARK: - Finding a list

    private enum Style { case number, ordinal }

    private struct Marker {
        let style: Style
        /// Nil for "finally", which can stand for any number after the second. It
        /// also tells that something took a while, so it only counts if a list was
        /// announced.
        let value: Int?
        let words: Range<Int>
        /// Where the text before it ends, without an "and" that belongs to it.
        let start: Int
    }

    private struct List {
        let start: Int
        var items: [Range<Int>] = []
        let isAnnounced: Bool
    }

    private static func list(startingAt first: Int, in fragments: [Fragment]) -> List? {
        guard let opening = marker(at: first, in: fragments), opening.value == 1 else { return nil }
        let isAnnounced = announcesAList(before: opening.start, in: fragments)
        var markers = [opening]
        var index = opening.words.upperBound
        while index < fragments.count {
            if let next = marker(at: index, in: fragments), next.style == opening.style {
                if next.value == markers.count + 1 || (next.value == nil && markers.count >= 2 && isAnnounced) {
                    markers.append(next)
                    index = next.words.upperBound
                    if next.value == nil { break }
                    continue
                }
                // The count jumps or starts again, so it is not one list.
                if next.value != nil { return nil }
            }
            index += 1
        }

        let fewest = opening.style == .number || isAnnounced ? 2 : 3
        guard markers.count >= fewest else { return nil }

        var list = List(start: opening.start, isAnnounced: isAnnounced)
        for (position, marker) in markers.enumerated() {
            let begin = marker.words.upperBound
            let isLast = position == markers.count - 1
            // The last item is one sentence; what follows it is text again.
            let end =
                isLast
                ? (fragments[begin...].firstIndex(where: \.endsSentence).map { $0 + 1 }
                    ?? fragments.count)
                : markers[position + 1].start
            guard end > begin, end - begin <= longestItem,
                fragments[begin..<end].contains(where: \.hasLetterOrNumber),
                !fragments[begin..<(end - 1)].contains(where: \.endsSentence),
                fragments[begin..<end].allSatisfy({ $0.spacing == .space })
            else { return nil }
            list.items.append(begin..<end)
        }
        return list
    }

    private static let ordinals: [String: Int] = [
        "first": 1, "firstly": 1, "second": 2, "secondly": 2, "third": 3, "thirdly": 3,
        "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9,
    ]
    private static let numbers: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9,
    ]

    private static func marker(at index: Int, in fragments: [Fragment]) -> Marker? {
        let key = fragments[index].key
        let style: Style
        let value: Int?
        let end: Int
        if key == "number", index + 1 < fragments.count, fragments[index].mark.isEmpty {
            let count = fragments[index + 1].key
            guard let number = numbers[count] ?? Int(count), (1...9).contains(number) else {
                return nil
            }
            (style, value, end) = (.number, number, index + 2)
        } else if let number = ordinals[key] {
            (style, value, end) = (.ordinal, number, index + 1)
        } else if key == "finally" || key == "lastly" {
            (style, value, end) = (.ordinal, nil, index + 1)
        } else {
            return nil
        }
        // A pause after it, as in "First, buy milk".
        guard let mark = fragments[end - 1].mark.last, ",:.".contains(mark) else { return nil }

        // And one before it, which may come before an "and": "eggs, and third, …".
        var start = index
        if start > 0, ["and", "then"].contains(fragments[start - 1].key),
            fragments[start - 1].mark.isEmpty
        {
            start -= 1
        }
        guard start == 0 || !fragments[start - 1].mark.isEmpty else { return nil }
        return Marker(style: style, value: value, words: index..<end, start: start)
    }

    private static let countedThings: Set<String> = [
        "things", "items", "steps", "reasons", "points", "questions", "tasks", "options",
        "ways", "parts", "changes", "topics", "goals", "list", "agenda", "following",
    ]

    /// "There are two reasons." or anything that ends in a colon.
    private static func announcesAList(before start: Int, in fragments: [Fragment]) -> Bool {
        guard start > 0 else { return false }
        if fragments[start - 1].mark.hasSuffix(":") { return true }
        var index = start - 1
        repeat {
            if countedThings.contains(fragments[index].key) { return true }
            index -= 1
        } while index >= 0 && !fragments[index].endsSentence
        return false
    }

    // MARK: - Writing it

    /// Returns where the text after the list begins.
    private static func write(_ list: List, in fragments: inout [Fragment]) -> Int {
        var items = list.items.map { Array(fragments[$0]) }
        for index in items.indices {
            let last = items[index].count - 1
            items[index][last].dropTrailingPauseMark()
            items[index][0].capitalise()
        }
        // Full stops on every item or on none.
        if !items.allSatisfy({ $0.last?.text.hasSuffix(".") == true }) {
            for index in items.indices where items[index].last?.mark == "." {
                items[index][items[index].count - 1].text.removeLast()
            }
        }

        var written: [Fragment] = []
        for (index, item) in items.enumerated() {
            let spacing: Fragment.Spacing = index == 0 && list.start == 0 ? .none : .line
            written.append(Fragment("\(index + 1).", spacing: spacing))
            written += item
        }

        let end = list.items[list.items.count - 1].upperBound
        if end < fragments.count { fragments[end].spacing = .paragraph }
        fragments.replaceSubrange(list.start..<end, with: written)
        if list.start > 0 {
            let before = list.start - 1
            let mark = fragments[before].mark
            if mark == "," || mark == ";" || (mark == "." && list.isAnnounced) {
                fragments[before].text.removeLast()
                fragments[before].text += ":"
            }
        }
        return list.start + written.count
    }
}
