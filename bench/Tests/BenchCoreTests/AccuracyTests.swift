import Testing
@testable import BenchCore

private func errors(_ edits: [Int]) -> [WordErrors] { edits.map { WordErrors(edits: $0, referenceWords: 10) } }

@Test(arguments: [
    // heard, is the last word missing
    ("please call me tomorrow", false),
    ("please call me", true),
    ("", true),
    // Misheard is an error, but the word was not left out.
    ("please call me too morrow", false),
    ("please call me borrow", false),
    // Other errors do not hide a missing ending.
    ("police call me", true),
    // The missing word is an earlier one.
    ("please me tomorrow", false),
])
func onlyALeftOutLastWordIsMissing(heard: String, isMissing: Bool) {
    #expect(ClipScore(reference: "PLEASE CALL ME TOMORROW", hypothesis: heard).lastWordMissing == isMissing)
}

@Test func theIntervalSurroundsTheRateAndShrinksWithMoreClips() throws {
    let few = (0..<20).map { ClipScore(reference: "a b c d e", hypothesis: $0.isMultiple(of: 4) ? "a b x d e" : "a b c d e") }
    let summary = try #require(AccuracySummary(few))
    #expect(summary.rate == 0.05)
    #expect(summary.interval.low < 0.05 && summary.interval.high > 0.05)
    let many = try #require(AccuracySummary(Array(repeating: few, count: 12).flatMap { $0 }))
    #expect(many.interval.high - many.interval.low < (summary.interval.high - summary.interval.low) / 2)
}

@Test func theSignTestMatchesValuesWorkedOutByHand() {
    // Ten out of ten: 2 / 2^10.
    #expect(abs(PairedComparison.signTest(10, 0) - 0.001953125) < 1e-9)
    // One against nine: 2 * (1 + 10) / 2^10.
    #expect(abs(PairedComparison.signTest(1, 9) - 0.021484375) < 1e-9)
    #expect(PairedComparison.signTest(5, 5) == 1)
    #expect(PairedComparison.signTest(0, 0) == 1)
}

@Test func aComparisonCountsClipsAndSeesThroughDifficulty() throws {
    // Hard and easy clips, and B is one word worse on every tenth clip.
    let a = (0..<200).map { $0 % 7 }
    let b = a.enumerated().map { $1 + ($0.isMultiple(of: 10) ? 1 : 0) }
    let result = try #require(PairedComparison(a: errors(a), b: errors(b)))
    #expect(result.better == 0 && result.worse == 20 && result.same == 180)
    #expect(result.pValue < 0.001)
    #expect(abs(result.rateChange - 0.01) < 1e-9)
    #expect(result.interval.low > 0)
}

@Test func identicalSidesShowNoDifference() throws {
    let result = try #require(PairedComparison(a: errors([1, 0, 2]), b: errors([1, 0, 2])))
    #expect(result.pValue == 1 && result.interval == Interval(low: 0, high: 0))
}
