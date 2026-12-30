import Foundation

/// Times from letting go of the key until the text appeared, in milliseconds.
///
/// Slow clips are never dropped, and a clip that never showed text still counts
/// against the share under the limit, because the person waited and got nothing.
public struct RivalLatencySummary: Codable, Equatable, Sendable {
    /// Clips that produced text, and so have a time.
    public let clips: Int
    /// Clips that produced nothing, or could not be timed.
    public let failed: Int
    public let minMs: Double
    /// The middle value: the average of the middle two when there are two.
    public let medianMs: Double
    /// The nearest-rank 50th percentile. For an even count this is the lower of
    /// the middle two, unlike the median.
    public let p50Ms: Double
    /// The nearest-rank 95th percentile, rounded up so a slow clip cannot hide.
    public let p95Ms: Double
    public let maxMs: Double
    public let meanMs: Double
    /// What the project's own goal asks for, so a rival can be held to it.
    public let limitMs: Double
    /// Share of every clip, failures included, that finished under the limit.
    public let shareUnderLimit: Double

    public init?(times: [Double], failed: Int, limitMs: Double = 500) {
        guard !times.isEmpty else { return nil }
        let sorted = times.sorted()
        guard let median = Statistics.median(of: times), let p50 = Statistics.percentile(50, of: times),
            let p95 = Statistics.percentile(95, of: times), let max = sorted.last, let min = sorted.first
        else { return nil }
        self.clips = times.count
        self.failed = failed
        self.minMs = min
        self.medianMs = median
        self.p50Ms = p50
        self.p95Ms = p95
        self.maxMs = max
        self.meanMs = times.reduce(0, +) / Double(times.count)
        self.limitMs = limitMs
        shareUnderLimit = Double(times.count { $0 < limitMs }) / Double(times.count + failed)
    }
}
