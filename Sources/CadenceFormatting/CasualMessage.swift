/// Makes one short message look typed by hand. Only used if someone asks for it.
enum CasualMessage {
    private static let mostWords = 12

    static func apply(to fragments: inout [Fragment], startsLowercase: Bool) {
        let last = fragments.count - 1
        let isOneSentence = !fragments.dropLast().contains(where: \.endsSentence)
        if isOneSentence, fragments.count <= mostWords, fragments[last].mark == ".",
            // "at 7 p.m." ends in a full stop anyway.
            !fragments[last].stem.contains("."),
            !FormatterVocabulary.abbreviations.contains(fragments[last].key),
            fragments.dropFirst().allSatisfy({ $0.spacing == .space })
        {
            fragments[last].text.removeLast()
        }
        guard startsLowercase else { return }
        for index in fragments.indices where index == 0 || fragments[index - 1].endsSentence {
            // Only words that are certainly no name: "Will" and "Rose" stay.
            guard FormatterVocabulary.neverNames.contains(fragments[index].key)
                || FormatterVocabulary.casualOpenings.contains(fragments[index].key),
                let first = fragments[index].stem.first
            else { continue }
            let start = fragments[index].stem.startIndex
            fragments[index].text.replaceSubrange(start...start, with: first.lowercased())
        }
    }
}
