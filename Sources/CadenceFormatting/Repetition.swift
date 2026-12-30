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

    static func collapse(in fragments: inout [Fragment]) {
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
