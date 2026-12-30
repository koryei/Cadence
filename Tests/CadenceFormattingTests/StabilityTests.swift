import CadenceFormatting
import Testing

/// Formatting twice must give the same text as formatting once.
///
/// The person may pass a dictation through the engine more than once, and the
/// seam allows it, so any rule that undoes another rule would show up here.
/// These are the pieces that pull rules against each other: a cue next to a
/// command, a number next to a correction, a mark on its own.
private let awkward = [
    "um", "Wait,", "wait no,", "four thousand", "twenty", "point", "five",
    "March", "fifth,", "three thirty PM", "dollars", "percent", "the", "the the",
    "hello.", "period,", "new paragraph,", "bullet point,", "comma,", "colon,",
    "no, I mean", "scratch that,", "—", ",", "\n", "\n\n", "I I", "first of all",
    "fifty fifty", "twenty twenty", "$35", "15%", "4,000", "3:30 PM", "- Milk",
]

@Test("Formatting twice changes nothing more", arguments: awkward)
func formattingTwiceIsStable(startingWith first: String) {
    var unstable: [String] = []
    for second in awkward {
        let input = [first, second].joined(separator: " ")
        let once = TranscriptFormatter.format(input)
        if TranscriptFormatter.format(once) != once { unstable.append(input) }
    }
    #expect(unstable.isEmpty)
}

/// The most awkward pieces, three at a time, because three rules can meet in
/// one place where two cannot. The whole list three at a time would be a slower
/// test than the rest of this module put together.
private let mostAwkward = [
    "wait no,", "four thousand", "period,", "the the", "new paragraph,", "March",
    "fifth,", "fifty fifty", "no, I mean", "scratch that,", "comma,", "3:30 PM",
    "$35", "um",
]

@Test("Three awkward pieces are stable", arguments: mostAwkward)
func threeAwkwardPiecesAreStable(startingWith first: String) {
    var unstable: [String] = []
    for second in mostAwkward {
        for third in mostAwkward {
            let input = [first, second, third].joined(separator: " ")
            let once = TranscriptFormatter.format(input)
            if TranscriptFormatter.format(once) != once { unstable.append(input) }
        }
    }
    #expect(unstable.isEmpty)
}

/// The same check on longer, realistic dictations, where several rules fire on
/// one piece of text.
private let realistic = [
    "seven thousand, wait no, four thousand",
    "Did you, did you take the trash out already",
    "Closing line for the newsletter. As always, if you have a story idea, let me know.",
    "Hey, just wanted to say great job on the presentation today.",
    "The invoice came to three thousand two hundred dollars, wait no, two thousand nine hundred dollars.",
    "Shopping, bullet point, milk, bullet point, eggs, bullet point, bread",
    "Dear Sam, new paragraph, thanks for your help with the report, new line, we could not have done it without you.",
    "Miguel said the deadline is March twenty first at nine thirty AM.",
    "It went up fifteen percent last quarter, and down five percent this one.",
    "So, um, the the plan is, wait no, the plan changed",
]

@Test("Realistic dictations are stable", arguments: realistic)
func realisticIsStable(_ input: String) {
    let once = TranscriptFormatter.format(input)
    #expect(TranscriptFormatter.format(once) == once)
}

/// Formatting never leaves a doubled space, a space before a mark, or a stray
/// run of line breaks, which is what a careless removal would leave behind.
@Test("Leaves no doubled spaces or floating marks", arguments: realistic + awkward)
func leavesNoDamage(_ input: String) {
    let text = TranscriptFormatter.format(input)
    #expect(!text.contains("  "))
    #expect(!text.contains(" ,"))
    #expect(!text.contains(" ."))
    #expect(!text.contains("\n\n\n"))
    #expect(text == text.trimmingWhitespace)
}

extension String {
    fileprivate var trimmingWhitespace: String {
        var text = self
        while let first = text.first, first.isWhitespace { text.removeFirst() }
        while let last = text.last, last.isWhitespace { text.removeLast() }
        return text
    }
}
