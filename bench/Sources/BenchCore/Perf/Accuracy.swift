import Foundation

/// How well one clip was transcribed. The scoring rule is `WordErrorRate`, the
/// same one behind every published figure.
public struct ClipScore: Codable, Equatable, Sendable {
    public let errors: WordErrors
    public let lastWordMissing: Bool

    public init(reference: String, hypothesis: String) {
        let truth = WordErrorRate.normalisedWords(reference)
        let heard = WordErrorRate.normalisedWords(hypothesis)
        let edits = WordErrorRate.editDistance(truth, heard)
        errors = WordErrors(edits: edits, referenceWords: truth.count)
        // Missing means left out: scoring without the last word must save one
        // whole error. A last word that was misheard is wrong, but not missing.
        lastWordMissing = !truth.isEmpty
            && WordErrorRate.editDistance(Array(truth.dropLast()), heard) == edits - 1
    }
}

public struct Interval: Codable, Equatable, Sendable {
    public let low, high: Double
}

public struct AccuracySummary: Codable, Equatable, Sendable {
    public let clips, words, edits: Int
    /// Share of words that are wrong, missing or extra.
    public let rate: Double
    /// With 95% confidence, the rate for other clips like these is in here.
    public let interval: Interval
    public let lastWordsMissing: Int

    public init?(_ scores: [ClipScore]) {
        guard !scores.isEmpty else { return nil }
        let errors = scores.map(\.errors)
        clips = scores.count
        words = errors.reduce(0) { $0 + $1.referenceWords }
        edits = errors.reduce(0) { $0 + $1.edits }
        rate = Bootstrap.rate(errors)
        interval = Bootstrap.interval(count: errors.count) { picks in Bootstrap.rate(picks.map { errors[$0] }) }
        lastWordsMissing = scores.count(where: \.lastWordMissing)
    }
}

/// Two sides on exactly the same clips.
public struct PairedComparison: Codable, Equatable, Sendable {
    /// Clips where B made fewer errors than A, or more.
    public let better, worse, same: Int
    /// The chance of a split at least this uneven if A and B were equally good.
    public let pValue: Double
    /// Error rate of B minus that of A, with its 95% confidence interval.
    public let rateChange: Double
    public let interval: Interval

    public init?(a: [WordErrors], b: [WordErrors]) {
        guard !a.isEmpty, a.count == b.count else { return nil }
        better = zip(a, b).count { $1.edits < $0.edits }
        worse = zip(a, b).count { $1.edits > $0.edits }
        same = a.count - better - worse
        pValue = Self.signTest(better, worse)
        rateChange = Bootstrap.rate(b) - Bootstrap.rate(a)
        // The same clips are drawn for both sides, which cancels out how hard
        // each clip is.
        interval = Bootstrap.interval(count: a.count) { picks in
            Bootstrap.rate(picks.map { b[$0] }) - Bootstrap.rate(picks.map { a[$0] })
        }
    }

    /// The exact two-sided sign test: how surprising is this many heads and
    /// tails from a fair coin? Clips without a difference say nothing.
    static func signTest(_ heads: Int, _ tails: Int) -> Double {
        let flips = heads + tails
        guard flips > 0 else { return 1 }
        var logChance = -Double(flips) * log(2)
        var total = 0.0
        for count in 0...min(heads, tails) {
            if count > 0 { logChance += log(Double(flips - count + 1)) - log(Double(count)) }
            total += exp(logChance)
        }
        return min(1, 2 * total)
    }
}

/// Estimates uncertainty by drawing the same number of clips again and again,
/// with repeats, and seeing how much the result moves. The seed is fixed, so the
/// same data always give the same interval.
enum Bootstrap {
    private static let rounds = 10_000

    static func rate(_ errors: [WordErrors]) -> Double {
        let words = errors.reduce(0) { $0 + $1.referenceWords }
        return words == 0 ? 0 : Double(errors.reduce(0) { $0 + $1.edits }) / Double(words)
    }

    static func interval(count: Int, of figure: ([Int]) -> Double) -> Interval {
        var random = SeededGenerator(seed: 1)
        let figures = (0..<rounds).map { _ in
            figure((0..<count).map { _ in Int.random(in: 0..<count, using: &random) })
        }.sorted()
        return Interval(low: figures[rounds * 25 / 1000], high: figures[rounds * 975 / 1000 - 1])
    }
}
