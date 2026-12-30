import Testing
@testable import BenchCore

@Test func p95OfTwentyRunsIsTheNineteenthFastest() {
    // 95% of 20 runs is 19 runs, so the 19th fastest is the answer.
    #expect(Statistics.percentile(95, of: (1...20).map(Double.init).shuffled()) == 19)
}

@Test func p95RoundsUpSoFewRunsCannotHideTheSlowOne() {
    // 95% of 10 runs is 9.5 runs. Rounding down would report 9 and hide the slowest.
    #expect(Statistics.percentile(95, of: (1...10).map(Double.init)) == 10)
}

@Test func medianOfAnEvenCountAveragesTheMiddleTwo() {
    #expect(Statistics.median(of: [400, 100, 300, 200]) == 250)
}

@Test func failedRunsCountAgainstTheTarget() throws {
    let summary = try #require(Statistics.summarise([100, 200, 300], failures: 1, limitMs: 500))
    #expect(summary.shareUnderLimit == 0.75)
}

@Test func exactlyTheLimitIsNotUnderTheLimit() throws {
    let summary = try #require(Statistics.summarise([499.9, 500], failures: 0, limitMs: 500))
    #expect(summary.shareUnderLimit == 0.5)
}

@Test func noTimingsGivesNoSummaryInsteadOfZero() {
    // A zero would look like a perfect result.
    #expect(Statistics.summarise([], failures: 3, limitMs: 500) == nil)
}
