/// Applies the corrections people make out loud.
///
/// "seven thousand, wait no, four thousand" becomes "4,000": the words before
/// the cue were withdrawn, the words after it replace them, and the cue itself
/// never reaches the page.
///
/// Taking away the wrong words is the worst thing this module could do, and
/// "wait", "no" and "sorry" are ordinary words: "there's no wait at the desk".
/// So a correction is only applied when both of these are true:
///
/// - A pause was written down in front of the cue.
/// - What follows clearly takes the place of what came before: a number for a
///   number, a name for a name, or a phrase that starts over with the same word,
///   as in "the red car, wait no, the blue car".
///
/// Otherwise every word stays, the cue included, so that the person can see what
/// they said and decide. Nothing is withdrawn across the end of a sentence.
enum SelfCorrection {
    static func apply(to fragments: inout [Fragment]) {
        let unchanged = fragments
        var index = 0
        while index < fragments.count {
            guard let cue = cue(at: index, in: fragments) else {
                index += 1
                continue
            }
            let cueEnd = index + cue.words.count
            guard let start = withdrawalStart(before: index, after: cueEnd, in: fragments) else {
                index = cueEnd
                continue
            }
            let spacing = fragments[index].spacing
            index = remove(start..<cueEnd, replacingWith: spacing, in: &fragments)
        }
        // Withdrawing everything would throw the dictation away, and keeping
        // words we cannot place on the page beats losing them.
        if !fragments.contains(where: \.hasLetterOrNumber) { fragments = unchanged }
    }

    // MARK: - The cues

    private struct Cue {
        let words: [String]
        /// Words that turn the cue back into ordinary speech. "No, I mean it"
        /// is a person insisting, not a correction.
        let cancelsWhenFollowedBy: Set<String>
        /// Whether a comma straight after the cue shows the filler "I mean,"
        /// rather than the start of a correction.
        let cancelsAfterComma: Bool
        /// Whether the cue only counts when a mark or the end of the text
        /// follows it. "Scratch that" is part of "scratch that itch".
        let needsMarkAfter: Bool

        init(
            _ words: [String], cancelsWhenFollowedBy: Set<String> = [],
            cancelsAfterComma: Bool = false, needsMarkAfter: Bool = false
        ) {
            self.words = words
            self.cancelsWhenFollowedBy = cancelsWhenFollowedBy
            self.cancelsAfterComma = cancelsAfterComma
            self.needsMarkAfter = needsMarkAfter
        }
    }

    /// Every cue is a phrase that people do not say except to correct
    /// themselves. "wait", "no" and "I mean" on their own are left out: they
    /// are ordinary words far more often than they are a correction.
    private static let cues: [Cue] = [
        // "Wait no longer" and "wait, no one told me" are not corrections.
        Cue(["wait", "no"], cancelsWhenFollowedBy: ["one", "matter", "more", "longer"]),
        Cue(["no", "wait"]),
        Cue(["scratch", "that"], needsMarkAfter: true),
        // "I'm sorry I meant to call" is an apology with an infinitive in it.
        Cue(["sorry", "i", "meant"], cancelsWhenFollowedBy: ["to"]),
        Cue(
            ["no", "i", "mean"],
            cancelsWhenFollowedBy: ["it", "that", "this", "so", "these", "those"],
            cancelsAfterComma: true),
    ]

    private static func cue(at index: Int, in fragments: [Fragment]) -> Cue? {
        for cue in cues {
            let end = index + cue.words.count
            guard end <= fragments.count,
                index > 0, !fragments[index - 1].mark.isEmpty || fragments[index - 1].isDash,
                cue.words.enumerated().allSatisfy({ offset, word in
                    fragments[index + offset].key == word
                })
            else { continue }
            if cue.cancelsAfterComma, fragments[end - 1].mark == "," { continue }
            if cue.needsMarkAfter, !isSetOffFromWhatFollows(after: end, in: fragments) {
                continue
            }
            if end < fragments.count, cue.cancelsWhenFollowedBy.contains(fragments[end].key) {
                continue
            }
            return cue
        }
        return nil
    }

    /// A word or the end of the text after the cue. "Scratch that itch" has a
    /// word there, so the cue is ordinary speech.
    private static func isSetOffFromWhatFollows(after end: Int, in fragments: [Fragment]) -> Bool {
        guard end < fragments.count else { return true }
        // A mark written straight after the cue, or a mark on its own.
        return !fragments[end - 1].mark.isEmpty || fragments[end].stem.isEmpty
    }

    // MARK: - How much to withdraw

    /// The most words a phrase that starts over can take back.
    private static let longestRestart = 5

    /// Where the withdrawn words begin, or nil when it is not clear what the
    /// correction replaces.
    private static func withdrawalStart(
        before cueStart: Int, after cueEnd: Int, in fragments: [Fragment]
    ) -> Int? {
        guard cueEnd < fragments.count, fragments[cueEnd].spacing == .space,
            fragments[cueStart].spacing == .space
        else { return nil }
        let first = sentenceStart(before: cueStart, in: fragments)
        guard first < cueStart else { return nil }

        // Numbers first: "four thousand three hundred, wait no, three thousand"
        // is a new number, not a phrase that starts over at "three".
        if isNumber(fragments[cueEnd]) {
            return numberStart(before: cueStart, from: first, replacement: cueEnd, in: fragments)
        }
        return restart(before: cueStart, from: first, replacement: cueEnd, in: fragments)
            ?? nameStart(before: cueStart, from: first, replacement: cueEnd, in: fragments)
    }

    /// The first word of the sentence, or of the part after the last pause, that
    /// a withdrawal may reach back to.
    private static func sentenceStart(before cueStart: Int, in fragments: [Fragment]) -> Int {
        var index = cueStart - 1
        guard !fragments[index].endsSentence else { return cueStart }
        while index > 0, fragments[index].spacing == .space, fragments[index - 1].mark.isEmpty,
            !fragments[index - 1].isDash
        {
            index -= 1
        }
        return index
    }

    private static func isNumber(_ fragment: Fragment) -> Bool {
        fragment.isNumberWord || fragment.isFigure
    }

    /// "fifteen dollars, wait no, fifty dollars". The unit belongs to the number,
    /// so it is only withdrawn when the new number brings one too.
    private static func numberStart(
        before cueStart: Int, from first: Int, replacement: Int, in fragments: [Fragment]
    ) -> Int? {
        var end = cueStart
        if SpokenNumbers.isUnitWord(fragments[end - 1]) {
            let rest = fragments[replacement...].drop { isNumber($0) && $0.mark.isEmpty }
            guard let unit = rest.first, SpokenNumbers.isUnitWord(unit) else { return nil }
            end -= 1
        }
        var start = end
        while start > first, isNumber(fragments[start - 1]) { start -= 1 }
        // "the red one, wait no, two of them": "one" is not a number there.
        guard start < end, !(end - start == 1 && fragments[start].key == "one") else { return nil }
        return start
    }

    /// "at the front, wait no, at the back" starts over at "at".
    private static func restart(
        before cueStart: Int, from first: Int, replacement: Int, in fragments: [Fragment]
    ) -> Int? {
        let key = fragments[replacement].key
        guard !["and", "or", "but", "so"].contains(key),
            let start = (first..<cueStart).last(where: { fragments[$0].key == key }),
            cueStart - start <= longestRestart
        else { return nil }
        guard FormatterVocabulary.isDeterminer(key) else { return start }

        // "The" is everywhere. In "the man in the red car, wait no, the woman" it
        // is not clear what the woman replaces, so the two phrases must match.
        var end = replacement
        while end + 1 < fragments.count, fragments[end].mark.isEmpty,
            fragments[end + 1].spacing == .space
        {
            end += 1
        }
        let isSameLength = end - replacement == cueStart - 1 - start
        return isSameLength || fragments[end].key == fragments[cueStart - 1].key ? start : nil
    }

    /// "to Bob Smith, wait no, Alice" withdraws the whole name.
    private static func nameStart(
        before cueStart: Int, from first: Int, replacement: Int, in fragments: [Fragment]
    ) -> Int? {
        func isName(_ index: Int) -> Bool {
            let fragment = fragments[index]
            return fragment.isPlainWord && fragment.stem.first?.isUppercase == true
                && fragment.key != "i" && !fragment.key.hasPrefix("i'")
        }
        guard isName(replacement) else { return nil }
        var start = cueStart
        while start > first, isName(start - 1) { start -= 1 }
        guard start < cueStart else { return nil }
        // The first word has a capital anyway: "Ask Bob" is not a name.
        if start == first, cueStart - start > 1 { return nil }
        return start
    }

    // MARK: - Making the change

    /// Removes a span and reports where the replacement's first word now sits.
    @discardableResult
    private static func remove(
        _ range: Range<Int>, replacingWith spacing: Fragment.Spacing, in fragments: inout [Fragment]
    ) -> Int {
        fragments.removeSubrange(range)
        let start = range.lowerBound
        guard start < fragments.count else {
            // The text now ends where the cue was, so a pause mark in front of
            // it has nothing left to separate.
            if start > 0 { fragments[start - 1].dropTrailingPauseMark() }
            return start
        }
        if start > 0 {
            // The comma that set the cue off marked the pause, not the text.
            fragments[start - 1].dropTrailingPauseMark()
            // A mark left behind belongs to the word in front of it.
            if fragments[start].stem.isEmpty {
                fragments[start].spacing = .none
            } else {
                fragments[start].spacing =
                    spacing == .line || spacing == .paragraph ? spacing : .space
            }
        } else {
            fragments[start].spacing = .none
        }
        return start
    }
}
