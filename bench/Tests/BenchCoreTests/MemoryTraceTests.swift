import Testing
@testable import BenchCore

private let megabyte = 1_048_576

/// - Parameter at: milliseconds.
private func sample(_ at: UInt64, host: Int, engine: Int?, resident: Int = 0, lifetime: Int = 0) -> MemorySample {
    MemorySample(
        at: at * 1_000_000,
        host: ProcessMemory(footprint: host * megabyte, resident: host * megabyte, lifetimeMaxFootprint: 0),
        engines: engine.map {
            [ProcessMemory(footprint: $0 * megabyte, resident: resident * megabyte, lifetimeMaxFootprint: lifetime * megabyte)]
        } ?? [])
}

@Test func memoryIsAddedAtTheSameInstantAndWeightedByTime() throws {
    let summary = try #require(MemorySummary([
        sample(0, host: 20, engine: nil),
        sample(100, host: 20, engine: nil),
        // The host peaks before the engine does, so 60 + 300 never happened.
        sample(110, host: 60, engine: 100, resident: 150, lifetime: 100),
        // Held for 90 ms, nine times as long as the sample before.
        sample(120, host: 20, engine: 300, resident: 500, lifetime: 310),
        sample(210, host: 20, engine: nil),
        // After the engine is gone, nothing counts any more.
        sample(900, host: 900, engine: nil),
    ], pressedAt: 100_000_000))
    #expect(summary.idleMB == 20)
    #expect(summary.peakMB == 320)
    #expect(summary.peakResidentMB == 520)
    #expect(summary.engineLifetimeMaxMB == 310)
    #expect(abs(summary.averageMB - (20 * 10 + 160 * 10 + 320 * 90) / 110.0) < 0.001)
    #expect(abs(summary.activeSeconds - 0.11) < 0.0001)
    #expect(summary.longestGapMs == 90)
    #expect(summary.curveMB == [320, 20])
}

@Test func withoutAnEngineThereIsNoResultInsteadOfASmallOne() {
    #expect(MemorySummary([sample(0, host: 20, engine: nil), sample(9, host: 20, engine: nil)], pressedAt: 0) == nil)
}

@Test(arguments: [(16, 8), (8, 2), (24, 12), (6, 0)])
func thePressureHelperLeavesEnoughMemory(physical: Int, most: Int) {
    #expect(PressureLimit.mostGB(physicalGB: physical) == most)
    #expect(throws: BenchError.self) { try PressureLimit.check(most + 1, physicalGB: physical) }
    #expect(throws: BenchError.self) { try PressureLimit.check(0, physicalGB: physical) }
}
