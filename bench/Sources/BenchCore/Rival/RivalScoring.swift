import Foundation

/// How close the text came to what a person would send without changing a
/// character.
///
/// This is the strict measure, and the one that matters to someone dictating:
/// capitals and punctuation count, because they are what the person sees and
/// what every rival is judged on. Only the whitespace around the whole text is
/// forgiven, and a run of spaces inside it counts as one space, because no
/// person can see the difference.
public struct ZeroEditScore: Codable, Equatable, Sendable {
    /// Words that would have to be changed, added or removed.
    public let edits: Int
    public let referenceWords: Int
    /// True when no text arrived at all. Such a clip is never a zero-edit clip.
    public let isEmpty: Bool

    public var isZero: Bool { edits == 0 && !isEmpty }

    public init(reference: String, heard: String) {
        let wanted = Self.words(reference)
        let said = Self.words(heard)
        referenceWords = wanted.count
        isEmpty = said.isEmpty
        // Nothing at all means every word is missing, which is as wrong as text
        // can be and must pull the rate down rather than vanish from it.
        edits = said.isEmpty ? wanted.count : WordErrorRate.editDistance(wanted, said)
    }

    /// Splits on whitespace and leaves every other character alone.
    public static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

/// The three accuracy figures for one app, all over every clip in the run.
///
/// Failed clips stay in the count: a clip that produced nothing is a clip the
/// person would have had to type by hand.
public struct RivalAccuracySummary: Codable, Equatable, Sendable {
    /// Clips that came out exactly as written, punctuation and all.
    public let zeroEditClips: Int
    /// Share of every clip. The headline figure.
    public let zeroEditRate: Double
    /// Clips with no wrong, missing or extra words. Capitals and punctuation do
    /// not count here, so this is the best the word error rate can look.
    public let cleanWordClips: Int
    public let cleanWordShare: Double
    /// Wrong, missing and extra words over every reference word, ignoring
    /// capitals and punctuation. The same rule as the rest of this folder.
    public let wordErrors: AccuracySummary

    public init?(_ runs: [RivalRun]) {
        guard !runs.isEmpty else { return nil }
        let scores = runs.map { ClipScore(reference: $0.reference, hypothesis: $0.heard) }
        guard let words = AccuracySummary(scores) else { return nil }
        wordErrors = words
        zeroEditClips = runs.count(where: { $0.zeroEdit.isZero })
        zeroEditRate = Double(zeroEditClips) / Double(runs.count)
        cleanWordClips = runs.count(where: { $0.wordErrors.edits == 0 })
        cleanWordShare = Double(cleanWordClips) / Double(runs.count)
    }
}
