/// Finds where someone said "start over" or "scratch that", to clear what came
/// before it. Only used if the person switched this on.
///
/// It reads the finished transcript, never a draft made during a pause. A draft of
/// "Start over with the new design" can end after two words, and would then look
/// exactly like the command.
public enum StartOver {
    private static let commands = [["start", "over"], ["scratch", "that"]]

    /// What was cleared, the command included, and what was said after it. Nil if
    /// nothing was cleared.
    ///
    /// The command has to be a sentence of its own: "Let's start over." and
    /// "Scratch that itch" are ordinary speech.
    public static func split(_ transcript: String) -> (discarded: String, kept: String)? {
        var fragments = Fragment.split(TranscriptFormatter.joinSegments(transcript))
        // The last one counts, because it clears the earlier ones too.
        guard let end = fragments.indices.reversed().first(where: { endsCommand($0, in: fragments) })
        else { return nil }
        let kept = Array(fragments[(end + 1)...])
        fragments.removeSubrange((end + 1)...)
        return (Fragment.join(fragments), Fragment.join(kept))
    }

    /// Whether a bracket or a quote is still open here. Then the words belong to
    /// something being told or cited.
    private static func isInsideAnAside(_ index: Int, in fragments: [Fragment]) -> Bool {
        let before = fragments[..<index].map(\.text).joined()
        func count(_ mark: Character) -> Int { before.count { $0 == mark } }
        return count("(") > count(")") || count("[") > count("]") || count("“") > count("”")
            || !count("\"").isMultiple(of: 2)
    }

    private static func endsCommand(_ last: Int, in fragments: [Fragment]) -> Bool {
        let first = last - 1
        // With nothing in front of it there is nothing to clear.
        guard first > 0, fragments[first - 1].endsSentence, fragments[first].mark.isEmpty,
            fragments[first].openingMark.isEmpty, !isInsideAnAside(first, in: fragments),
            commands.contains([fragments[first].key, fragments[last].key])
        else { return false }
        // "Start over?" is a question, not a request.
        guard !fragments[last].mark.contains("?") else { return false }
        return fragments[last].endsSentence
            || (last == fragments.count - 1 && fragments[last].mark.isEmpty)
    }
}
