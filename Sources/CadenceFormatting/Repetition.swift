/// Collapses the stutters and repeats that speech carries but writing does not.
///
/// "the the", "I I" and "did you, did you take the trash out" lose their second
/// copy. A repeat is only ever collapsed when the two copies sit next to each
/// other inside one sentence, so "It works. It works." and "no, no, thank you"
/// keep both, and a repeated number keeps both too: "twenty twenty" is a year,
/// not a stutter, and "5 5 5" is part of a phone number.
///
/// People also repeat words on purpose: "New York, New York", "over and over and
/// over", "I know, I know". So only small words that carry no meaning of their
/// own count as a stutter, or a phrase that begins with one and then goes on.
enum Repetition {
    /// The longest repeat that is treated as a stutter. A whole clause said
    /// twice is usually a person insisting, not a slip.
    private static let longestRun = 4

    /// The longest phrase, in words, that is checked for a loop. A speech model
    /// that gets stuck repeats anything from one word to a whole sentence.
    private static let longestLoop = 64

    /// This many copies in a row is a stuck speech model, not a person.
    private static let loopCopies = 3

    /// People do say "no, no, no" and "very very very", so these words need
    /// more copies before they count as a loop.
    private static let emphaticCopies = 6

    static func collapse(in fragments: inout [Fragment]) {
        collapseLoops(in: &fragments)
        var index = 1
        while index < fragments.count {
            guard let length = repeatedRun(startingAt: index, in: fragments) else {
                index += 1
                continue
            }
            fragments.removeSubrange(index..<(index + length))
            // The comma between the two copies marked the pause.
            fragments[index - 1].dropTrailingPauseMark()
            // The word that follows may repeat again: "the the the".
        }
    }

    /// Keeps one copy of a word, phrase or sentence that comes three or more
    /// times in a row, such as "Formatic. Formatic. Formatic."
    ///
    /// Numbers are never touched: "5 5 5" is part of a phone number.
    private static func collapseLoops(in fragments: inout [Fragment]) {
        var start = 0
        while start < fragments.count {
            guard let loop = loop(startingAt: start, in: fragments) else {
                start += 1
                continue
            }
            // The mark that closed the last copy now closes the one that stays.
            let closing = fragments[start + loop.length * loop.copies - 1].mark
            fragments.removeSubrange((start + loop.length)..<(start + loop.length * loop.copies))
            let last = start + loop.length - 1
            if fragments[last].mark.isEmpty || fragments[last].mark == "," {
                fragments[last].text =
                    fragments[last].openingMark + fragments[last].stem + closing
            }
        }
    }

    /// The shortest phrase at `start` that loops, and how many copies it has.
    private static func loop(
        startingAt start: Int, in fragments: [Fragment]
    ) -> (length: Int, copies: Int)? {
        let longest = min(longestLoop, (fragments.count - start) / loopCopies)
        guard longest > 0 else { return nil }
        for length in 1...longest {
            var copies = 1
            while isCopy(at: start + length * copies, of: start, length: length, in: fragments) {
                copies += 1
            }
            guard copies >= loopCopies else { continue }

            let phrase = fragments[start..<(start + length)]
            if phrase.allSatisfy(isNumber) { continue }
            let isEmphatic = phrase.allSatisfy {
                FormatterVocabulary.emphaticWords.contains($0.key)
            }
            if isEmphatic, copies < emphaticCopies { continue }
            return (length, copies)
        }
        return nil
    }

    /// Whether the words at `copy` say the same as those at `original`. A copy
    /// never reaches across a line break, which the person asked for.
    private static func isCopy(
        at copy: Int, of original: Int, length: Int, in fragments: [Fragment]
    ) -> Bool {
        guard copy + length <= fragments.count else { return false }
        return (0..<length).allSatisfy { offset in
            let word = fragments[copy + offset]
            return word.spacing == .space && !word.key.isEmpty
                && word.key == fragments[original + offset].key
        }
    }

    private static func isNumber(_ word: Fragment) -> Bool {
        word.isNumberWord || word.key.contains(where: \.isNumber)
    }

    private static func repeatedRun(startingAt index: Int, in fragments: [Fragment]) -> Int? {
        for length in stride(from: longestRun, through: 1, by: -1) {
            guard index - length >= 0, index + length <= fragments.count else { continue }
            let first = fragments[(index - length)..<index]
            let second = fragments[index..<(index + length)]

            guard !first.contains(where: \.endsSentence),
                !second.contains(where: \.endsSentence),
                second.contains(where: \.hasLetterOrNumber),
                second.allSatisfy({ $0.spacing == .space }),
                !first.contains(where: \.isNumberWord),
                !second.contains(where: \.isNumberWord),
                zip(first, second).allSatisfy({ $0.key == $1.key })
            else { continue }

            guard !second.contains(where: { $0.key.contains(where: \.isNumber) }) else { continue }
            let key = fragments[index].key
            if length == 1 {
                guard FormatterVocabulary.stutters.contains(key) else { continue }
            } else {
                guard FormatterVocabulary.stutters.contains(key)
                    || FormatterVocabulary.questionOpenings.contains(key),
                    index + length < fragments.count, second.last?.mark.isEmpty == true
                else { continue }
            }
            return length
        }
        return nil
    }
}
