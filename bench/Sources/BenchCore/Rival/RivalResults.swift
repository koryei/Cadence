import Foundation

/// Who was measured, and where. A time without these is not a result.
public struct RivalAppInfo: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let version: String
    /// "local" or "cloud": where the app does the work.
    public let processing: String
    /// Region and connection, in the person's own words.
    public let network: String

    public init(id: String, name: String, version: String, processing: String, network: String) {
        self.id = id
        self.name = name
        self.version = version
        self.processing = processing
        self.network = network
    }
}

/// What the run was surrounded by, like the heading of the speed test.
public struct RivalSurroundings: Codable, Equatable, Sendable {
    /// The Mac's model identifier, for example "Mac14,5".
    public let macModel: String
    /// The processor, for example "Apple M4 Pro".
    public let chip: String
    /// For example "15.3.1".
    public let macOS: String
    public let app: RivalAppInfo
    /// The sound device that stood in for a microphone.
    public let device: String
    public let hotkey: String
    public let style: RivalAppSettings.Style
    public let timeoutSeconds: Double
    public let settleSeconds: Double
    public let startedAt: Date

    public init(
        macModel: String, chip: String, macOS: String, app: RivalAppInfo, device: String, hotkey: String,
        style: RivalAppSettings.Style, timeoutSeconds: Double, settleSeconds: Double, startedAt: Date
    ) {
        self.macModel = macModel
        self.chip = chip
        self.macOS = macOS
        self.app = app
        self.device = device
        self.hotkey = hotkey
        self.style = style
        self.timeoutSeconds = timeoutSeconds
        self.settleSeconds = settleSeconds
        self.startedAt = startedAt
    }
}

public enum RivalOutcome: String, Codable, Sendable {
    case ok, failed
}

/// One clip, as one app handled it.
public struct RivalRun: Codable, Equatable, Sendable {
    public let clip: String
    /// The words the clip says, kept so the file can be scored again later.
    public let reference: String
    public let outcome: RivalOutcome
    /// Why the clip failed, in plain words. Nil when text arrived.
    public let failure: String?
    /// What appeared in the field for this clip.
    public let heard: String
    /// From letting go of the key until the text appeared. Nil when nothing did.
    public let latencyMs: Double?
    /// Readings from the key press until the text was read.
    public let memory: RivalMemorySummary?
    public let zeroEdit: ZeroEditScore
    public let wordErrors: WordErrors

    public init(
        clip: String, reference: String, heard: String, latencyMs: Double?, memory: RivalMemorySummary?,
        failure: String?
    ) {
        self.clip = clip
        self.reference = reference
        self.heard = heard
        self.latencyMs = latencyMs
        self.memory = memory
        self.failure = failure
        outcome = failure == nil ? .ok : .failed
        // Scored from whatever arrived, so a failed clip pulls the accuracy
        // down instead of quietly leaving the count.
        zeroEdit = ZeroEditScore(reference: reference, heard: heard)
        wordErrors = WordErrorRate.compare(reference: reference, hypothesis: heard)
    }
}

/// The raw results file: enough to recompute every table.
public struct RivalResults: Codable, Equatable, Sendable {
    public let surroundings: RivalSurroundings
    public private(set) var runs: [RivalRun] = []
    /// Set when the run had to stop before the last clip.
    public var stoppedEarly: String?
    /// Time spent measuring, in seconds.
    public var busySeconds = 0.0

    public init(surroundings: RivalSurroundings) {
        self.surroundings = surroundings
    }

    public mutating func add(_ run: RivalRun) { runs.append(run) }

    public var failures: Int { runs.count { $0.outcome == .failed } }

    /// Every run, with the same field names as the JSON, so a reader can
    /// recompute the tables.
    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(self)
    }
}
