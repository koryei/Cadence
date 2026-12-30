/// Summary figures for a list of timings. No run is ever dropped.
public struct Summary: Codable, Equatable, Sendable {
    public let count: Int
    public let medianMs: Double
    public let p95Ms: Double
    public let maxMs: Double
    /// Share of runs strictly under the limit, from 0 to 1.
    public let shareUnderLimit: Double
}

public enum Statistics {
    /// Nearest-rank percentile: the smallest value that at least `percent` % of
    /// the values do not exceed. It always returns a time that really happened,
    /// instead of a blend of two neighbours.
    public static func percentile(_ percent: Double, of values: [Double]) -> Double? {
        guard !values.isEmpty, percent > 0, percent <= 100 else { return nil }
        let sorted = values.sorted()
        let rank = Int((percent / 100 * Double(sorted.count)).rounded(.up))
        return sorted[max(rank, 1) - 1]
    }

    /// The middle value, or the average of the middle two for an even count.
    public static func median(of values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// Summarises successful timings. A failed run has no time, but it still
    /// counts against the share, because the user did not get their text.
    public static func summarise(_ timings: [Double], failures: Int, limitMs: Double) -> Summary? {
        guard let median = median(of: timings), let p95 = percentile(95, of: timings), let max = timings.max() else {
            return nil
        }
        let underLimit = timings.count { $0 < limitMs }
        return Summary(
            count: timings.count, medianMs: median, p95Ms: p95, maxMs: max,
            shareUnderLimit: Double(underLimit) / Double(timings.count + failures))
    }
}
