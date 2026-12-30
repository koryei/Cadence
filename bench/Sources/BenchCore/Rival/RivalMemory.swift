import Foundation

/// One reading of the app under test, taken while its text was on the way.
public struct RivalMemorySample: Codable, Equatable, Sendable {
    /// Milliseconds since the hotkey was pressed.
    public let atMs: Double
    /// Memory footprint of the app and every helper process it started, in
    /// bytes. Helpers count because an app that runs its engine in a second
    /// process still costs the person that memory.
    public let footprint: Int
    /// How many processes the reading covered, so a missing helper is visible.
    public let processes: Int

    public init(atMs: Double, footprint: Int, processes: Int) {
        self.atMs = atMs
        self.footprint = footprint
        self.processes = processes
    }
}

/// What a dictation cost in memory, from the key press until the text was read.
public struct RivalMemorySummary: Codable, Equatable, Sendable {
    public let samples: Int
    /// Each reading stands for the time until the next one, so a moment when
    /// the sampler was held up does not count for less.
    public let averageMB: Double
    public let peakMB: Double
    /// The limit the owner set for a dictation app, in MB.
    public let limitMB: Double
    /// Strictly under the limit, because the owner said "under 200 MB".
    public let underLimit: Bool
    /// The longest time between two readings. A short peak could hide in there.
    public let longestGapMs: Double

    public init?(_ samples: [RivalMemorySample], limitMB: Double = 200) {
        guard let first = samples.first, let last = samples.last, last.atMs >= first.atMs else { return nil }
        self.samples = samples.count
        self.limitMB = limitMB
        let peak = samples.map { Double($0.footprint) }.max() ?? Double(first.footprint)
        peakMB = peak / 1_000_000
        underLimit = peakMB < limitMB

        var weighted = 0.0
        var span = 0.0
        var longestGap = 0.0
        for (index, sample) in samples.dropLast().enumerated() {
            let next = samples[index + 1]
            let weight = max(next.atMs - sample.atMs, 0)
            weighted += Double(sample.footprint) * weight
            span += weight
            longestGap = max(longestGap, weight)
        }
        averageMB = span > 0 ? weighted / span / 1_000_000 : Double(first.footprint) / 1_000_000
        longestGapMs = longestGap
    }
}
