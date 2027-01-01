/// Turns a speech transcript into the text a writer would have typed.
///
/// The work is a fixed order of small rules, each one a plain function over a
/// list of words:
///
/// 1. Line breaks that landed in the middle of a sentence become the space they
///    really were, and punctuation that arrived as a word of its own joins the
///    word before it.
/// 2. Spoken commands, such as "new paragraph" and "question mark", become the
///    marks they name.
/// 3. Stutters and repeated words collapse to one.
/// 4. Corrections said out loud, such as "wait no", withdraw what they correct.
/// 5. A list that was counted out loud becomes a list.
/// 6. Dates, times, years, ordinals, phone numbers, decimals, money, percentages
///    and numbers become figures, and figures and addresses the engine wrote
///    loosely are written properly.
/// 7. Sentences get their capitals and their final full stop.
///
/// Removing the words of "wait no" can bring a spoken command next to a full
/// stop, which changes what the command is set off by, so the rules are run
/// again until the text stops changing: at most five times, and one is enough
/// for ordinary dictation. The result is therefore a fixed point of the rules,
/// which is what lets a transcript be formatted twice without drifting.
///
/// The formatter never adds meaning: it removes what the speaker withdrew, and
/// writes in figures and marks what they said. Where a rule cannot be sure, it
/// leaves the text alone. Nothing here talks to the network, reads a file or
/// uses a framework, so it behaves the same on Linux and on a Mac.
public enum TranscriptFormatter {
    /// Five runs is more than any transcript has needed in testing, and the
    /// loop stops as soon as the text stops changing, so ordinary dictation pays
    /// for two. The cap is there so that a rule that fought another one forever
    /// could not hold up a dictation.
    private static let mostRuns = 5

    /// Formats a whole dictation.
    ///
    /// The result is what should be inserted at the cursor. Empty input returns
    /// empty output; anything else always returns at least the words it was
    /// given.
    public static func format(_ transcript: String, style: WritingStyle = .plain) -> String {
        guard !transcript.isEmpty else { return "" }
        var text = run(transcript, style)
        for _ in 1..<mostRuns {
            let next = run(text, style)
            if next == text { break }
            text = next
        }
        return text
    }

    /// Undoes the line breaks of the speech engine. Call it once, on the engine's
    /// own text, before anything else.
    ///
    /// Whisper works through a recording in segments of a few seconds and writes
    /// each one on a line of its own. Those breaks say nothing about what the
    /// person meant, wherever they fall. Only a spoken "new line" or "new
    /// paragraph" makes a break, and `format` writes those afterwards.
    public static func joinSegments(_ transcript: String) -> String {
        var fragments = Fragment.split(transcript)
        LineBreaks.removeAll(from: &fragments)
        return Fragment.join(fragments)
    }

    /// One run of every rule.
    private static func run(_ transcript: String, _ style: WritingStyle) -> String {
        var fragments = Fragment.split(transcript)
        guard !fragments.isEmpty else { return "" }

        if style.isCode {
            // "port eight thousand" is not "8,000", and "git add ." needs its dot.
            // So only what the person took back or tripped over goes.
            if style != .terminal { VoiceCommands.apply(to: &fragments) }
            Repetition.collapse(in: &fragments)
            SelfCorrection.apply(to: &fragments)
            return Fragment.join(fragments)
        }

        LineBreaks.repair(&fragments)
        VoiceCommands.apply(to: &fragments)
        Repetition.collapse(in: &fragments)
        SelfCorrection.apply(to: &fragments)
        FigureCorrection.apply(to: &fragments)
        SpokenLists.apply(to: &fragments)
        SpokenDates.apply(to: &fragments)
        SpokenTimes.apply(to: &fragments)
        SpokenYears.apply(to: &fragments)
        SpokenOrdinals.apply(to: &fragments)
        SpokenDigits.apply(to: &fragments)
        SpokenDecimals.apply(to: &fragments)
        SpokenNumbers.apply(to: &fragments)
        WrittenFigures.apply(to: &fragments)
        Addresses.apply(to: &fragments)
        Marks.repair(&fragments)
        SentenceShape.apply(&fragments)

        return Fragment.join(fragments)
    }
}
