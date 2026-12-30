/// The memory of one program at one moment, in bytes.
public struct ProcessMemory: Sendable, Equatable {
    /// "Memory footprint", the figure Activity Monitor shows.
    public var footprint: Int
    /// Everything in physical memory, including files mapped from the drive,
    /// such as the speech model. The footprint leaves those out.
    public var resident: Int
    /// The highest footprint so far, noted by macOS itself without gaps.
    public var lifetimeMaxFootprint: Int

    public init(footprint: Int, resident: Int, lifetimeMaxFootprint: Int) {
        self.footprint = footprint
        self.resident = resident
        self.lifetimeMaxFootprint = lifetimeMaxFootprint
    }
}

/// Cadence's code and its engines, read directly after each other.
public struct MemorySample: Sendable {
    public let at: Moment
    public let host: ProcessMemory
    public let engines: [ProcessMemory]

    public init(at: Moment, host: ProcessMemory, engines: [ProcessMemory]) {
        self.at = at
        self.host = host
        self.engines = engines
    }

    var footprint: Int { engines.reduce(host.footprint) { $0 + $1.footprint } }
    var resident: Int { engines.reduce(host.resident) { $0 + $1.resident } }
}

/// Memory from key press until the engine is gone, in MB.
public struct MemorySummary: Codable, Equatable, Sendable {
    /// Just before the key press, with no engine running.
    public let idleMB: Double?
    public let averageMB, peakMB: Double
    public let averageResidentMB, peakResidentMB: Double
    /// Highest footprint of the engine and of the process hosting Cadence's
    /// code. They may have been reached at different moments, so do not add them.
    public let engineLifetimeMaxMB, hostLifetimeMaxMB: Double
    public let activeSeconds: Double
    public let samples: Int
    /// The longest time without a sample. A short peak could hide in there.
    public let longestGapMs: Double
    /// The highest footprint in each tenth of a second since the key press.
    public let curveMB: [Double]

    /// - Parameter pressedAt: samples before this are idle, all later ones
    ///   count until the first one after the last engine was seen.
    public init?(_ samples: [MemorySample], pressedAt: Moment) {
        let idle = samples.filter { $0.at < pressedAt && $0.engines.isEmpty }
        let later = samples.filter { $0.at >= pressedAt }
        guard let lastEngine = later.lastIndex(where: { !$0.engines.isEmpty }) else { return nil }
        let active = later[...min(lastEngine + 1, later.count - 1)]
        guard let first = active.first, let last = active.last, last.at > first.at else { return nil }

        // Each sample stands for the time until the next one, so moments when
        // the sampler was held up do not count for less.
        var footprintTime = 0.0, residentTime = 0.0, longestGap: Moment = 0
        for (sample, next) in zip(active, active.dropFirst()) {
            let length = Double(next.at - sample.at)
            footprintTime += Double(sample.footprint) * length
            residentTime += Double(sample.resident) * length
            longestGap = max(longestGap, next.at - sample.at)
        }
        let duration = Double(last.at - first.at)
        var curve: [Double] = []
        for sample in active {
            let slot = Int((sample.at - first.at) / 100_000_000)
            while curve.count <= slot { curve.append(0) }
            curve[slot] = max(curve[slot], Self.rounded(sample.footprint))
        }

        idleMB = Statistics.median(of: idle.map { Self.megabytes(Double($0.footprint)) })
        averageMB = Self.megabytes(footprintTime / duration)
        averageResidentMB = Self.megabytes(residentTime / duration)
        peakMB = Self.megabytes(Double(active.map(\.footprint).max() ?? 0))
        peakResidentMB = Self.megabytes(Double(active.map(\.resident).max() ?? 0))
        engineLifetimeMaxMB = Self.megabytes(
            Double(active.flatMap(\.engines).map(\.lifetimeMaxFootprint).max() ?? 0))
        hostLifetimeMaxMB = Self.megabytes(Double(active.map(\.host.lifetimeMaxFootprint).max() ?? 0))
        activeSeconds = duration / 1_000_000_000
        self.samples = active.count
        longestGapMs = Double(longestGap) / 1_000_000
        curveMB = curve
    }

    private static func megabytes(_ bytes: Double) -> Double { bytes / 1_048_576 }
    private static func rounded(_ bytes: Int) -> Double { (megabytes(Double(bytes)) * 10).rounded() / 10 }
}
