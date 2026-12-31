/// Lays a dictated email out the way people type one.
///
///     Hi Sam,
///
///     The report is ready.
///
///     Thanks,
///     Rachel
///
/// Only line breaks and the marks around the greeting and sign-off change.
enum EmailLayout {
    static func apply(to fragments: inout [Fragment]) {
        let body = separateGreeting(in: &fragments)
        guard body < fragments.count else { return }
        if !separateSignOff(in: &fragments, after: body) {
            SentenceShape.addFinalFullStop(to: &fragments, evenAfterOneSentence: true)
        }
    }

    // MARK: - Greeting

    private static let people: Set<String> = [
        "all", "everyone", "everybody", "team", "there", "folks", "guys", "both",
    ]

    /// Returns where the message itself begins: 0 without a greeting.
    private static func separateGreeting(in fragments: inout [Fragment]) -> Int {
        var end: Int
        if ["hi", "hey", "hello", "dear"].contains(fragments[0].key) {
            end = 1
        } else if fragments.count > 1, fragments[0].key == "good",
            ["morning", "afternoon", "evening"].contains(fragments[1].key)
        {
            end = 2
        } else {
            return 0
        }

        let nameEnd = self.nameEnd(from: end, in: fragments)
        if fragments[end - 1].mark == "," {
            // "Hi, Carlos. We got it": Whisper sets the name apart.
            if let nameEnd, fragments[nameEnd - 1].mark != "," {
                fragments[end - 1].dropTrailingPauseMark()
                end = nameEnd
            }
        } else if fragments[end - 1].mark.isEmpty, let nameEnd {
            end = nameEnd
        } else if !["!", "."].contains(fragments[end - 1].mark) {
            return 0
        }
        guard end < fragments.count else { return 0 }

        if fragments[end - 1].mark == "." {
            fragments[end - 1].text.removeLast()
            fragments[end - 1].text += ","
        }
        fragments[end].spacing = .paragraph
        fragments[end].capitalise()
        return end
    }

    /// Where a name of up to three words ends, if a pause follows it.
    private static func nameEnd(from start: Int, in fragments: [Fragment]) -> Int? {
        for index in start..<min(start + 3, fragments.count) {
            guard isName(fragments[index]) || people.contains(fragments[index].key) else {
                return nil
            }
            if [",", ".", "!"].contains(fragments[index].mark) { return index + 1 }
            guard fragments[index].mark.isEmpty else { return nil }
        }
        return nil
    }

    private static func isName(_ fragment: Fragment) -> Bool {
        fragment.isPlainWord && fragment.stem.first?.isUppercase == true
            && !fragment.key.contains("'") && fragment.key != "i"
            && !FormatterVocabulary.neverNames.contains(fragment.key)
            && !FormatterVocabulary.casualOpenings.contains(fragment.key)
    }

    // MARK: - Sign-off

    private static let closings: [[String]] = [
        ["thanks"], ["thanks", "again"], ["thanks", "so", "much"], ["many", "thanks"],
        ["thank", "you"], ["best"], ["best", "regards"], ["kind", "regards"],
        ["warm", "regards"], ["regards"], ["all", "the", "best"], ["cheers"], ["sincerely"],
        ["yours", "sincerely"], ["talk", "soon"], ["see", "you", "then"], ["see", "you", "soon"],
    ]

    /// Returns whether there was one.
    private static func separateSignOff(in fragments: inout [Fragment], after body: Int) -> Bool {
        let last = sentenceStart(before: fragments.count, in: fragments)
        // "Thank you. Andre Williams." arrives as two sentences.
        if last > body, closing(at: last, in: fragments) == nil,
            isWholeName(last..<fragments.count, in: fragments)
        {
            let start = sentenceStart(before: last, in: fragments)
            if start > body, closing(at: start, in: fragments) == last {
                sign(closing: start, name: last, in: &fragments)
                return true
            }
        }
        guard last > body, fragments[last - 1].endsSentence else { return false }

        if let end = closing(at: last, in: fragments) {
            if end == fragments.count {
                fragments[last].spacing = .paragraph
                return true
            }
            // "Best Buy." is a shop: a single word needs its comma.
            let isSure = end - last > 1 || fragments[end - 1].mark == ","
            if isSure, isWholeName(end..<fragments.count, in: fragments) {
                sign(closing: last, name: end, in: &fragments)
                return true
            }
        }
        // "Thanks for your help." closes the message, on a line of its own.
        let key = fragments[last].key
        if key == "thanks" || (key == "thank" && last + 1 < fragments.count
            && fragments[last + 1].key == "you")
        {
            fragments[last].spacing = .paragraph
        }
        return false
    }

    /// Where the closing phrase that starts here ends. The longest one wins.
    private static func closing(at start: Int, in fragments: [Fragment]) -> Int? {
        closings.filter { words in
            start + words.count <= fragments.count
                && words.indices.allSatisfy { fragments[start + $0].key == words[$0] }
                && fragments[start..<(start + words.count - 1)].allSatisfy(\.mark.isEmpty)
        }.map { start + $0.count }.max()
    }

    private static func isWholeName(_ range: Range<Int>, in fragments: [Fragment]) -> Bool {
        (1...3).contains(range.count) && range.allSatisfy { isName(fragments[$0]) }
            && fragments[range].dropLast().allSatisfy(\.mark.isEmpty)
            && ["", "."].contains(fragments[range.upperBound - 1].mark)
    }

    private static func sign(closing start: Int, name: Int, in fragments: inout [Fragment]) {
        fragments[start].spacing = .paragraph
        if fragments[name - 1].mark == "." { fragments[name - 1].text.removeLast() }
        if fragments[name - 1].mark.isEmpty { fragments[name - 1].text += "," }
        fragments[name].spacing = .line
        let last = fragments.count - 1
        if fragments[last].mark == "." { fragments[last].text.removeLast() }
    }

    private static func sentenceStart(before end: Int, in fragments: [Fragment]) -> Int {
        var index = end - 1
        while index > 0, !fragments[index - 1].endsSentence { index -= 1 }
        return index
    }
}
