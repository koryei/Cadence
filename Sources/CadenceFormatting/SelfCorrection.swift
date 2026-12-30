/// Applies the corrections people make out loud.
///
/// "seven thousand, wait no, four thousand" becomes "4,000": the words before
/// the cue were withdrawn, the words after it replace them, and the cue itself
/// never reaches the page.
///
/// The judgement is how much of what came before to withdraw. Three cases cover
/// what people actually say, and each one is bounded on purpose:
///
/// - A number phrase just before the cue is withdrawn whole, because "seven
///   thousand" is one idea, and replacing only "thousand" would leave
///   "seven 4,000".
/// - A replacement that begins with "the", "a", "my" and the like is restating
///   a whole noun phrase, so the phrase it restates is withdrawn: "the red car,
///   wait no, the blue car". If no such phrase is in front of the cue, nothing
///   is touched.
/// - Anything else withdraws the single word before the cue, which is what
///   "send it to Bob, wait no, Alice" and "Tuesday, wait no, Wednesday" need.
///
/// A withdrawal never crosses the end of a sentence, so a cue can never swallow
/// the sentence before it.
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
            guard let span = withdrawal(before: index, after: cueEnd, in: fragments) else {
                index = cueEnd
                continue
            }
            let spacing = fragments[index].spacing
            index = remove(span.lowerBound..<cueEnd, replacingWith: spacing, in: &fragments)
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
        Cue(["wait", "no"]),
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

    private static func withdrawal(
        before cueStart: Int, after cueEnd: Int, in fragments: [Fragment]
    ) -> Range<Int>? {
        // A cue that starts a line, the whole dictation, or a sentence whose
        // only word is a spoken mark has nothing in front of it to withdraw.
        guard cueStart > 0, fragments[cueStart].spacing == .space,
            fragments[cueStart - 1].hasLetterOrNumber
        else {
            return cueStart..<cueEnd
        }
        // With no word after it, the cue is dropped and the words before it
        // stay: there is nothing to put in their place. A mark on its own is
        // not a word.
        var after = cueEnd
        while after < fragments.count, fragments[after].stem.isEmpty { after += 1 }
        guard after < fragments.count else { return cueStart..<cueEnd }

        let start: Int
        if let numberStart = SpokenNumbers.figureEnding(before: cueStart, in: fragments) {
            start = numberStart
        } else if FormatterVocabulary.isDeterminer(fragments[cueEnd].key) {
            guard let determiner = determinerStart(before: cueStart, in: fragments) else {
                return nil
            }
            start = determiner
        } else {
            start = cueStart - 1
        }
        return max(start, sentenceStart(before: cueStart, in: fragments))..<cueEnd
    }

    /// The last place a withdrawal may reach back to: the start of the sentence
    /// the cue sits in.
    private static func sentenceStart(before cueStart: Int, in fragments: [Fragment]) -> Int {
        var index = cueStart - 1
        while index > 0 {
            if fragments[index].endsSentence { return index + 1 }
            if fragments[index].spacing != .space { return index }
            index -= 1
        }
        return fragments[0].endsSentence ? 1 : 0
    }

    private static func determinerStart(before cueStart: Int, in fragments: [Fragment]) -> Int? {
        var index = cueStart - 1
        while index >= 0 {
            if FormatterVocabulary.isDeterminer(fragments[index].key) { return index }
            if fragments[index].endsSentence { return nil }
            if fragments[index].spacing != .space { return nil }
            index -= 1
        }
        return nil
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
