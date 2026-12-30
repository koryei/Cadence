/// What PerfBench and a worker say to each other, as one line of JSON each.
public struct WorkerCommand: Codable, Sendable {
    public enum Action: String, Codable, Sendable {
        /// Press, speak and release for every clip, then report.
        case dictate
        /// Time the path from 48 kHz sound to what the engine reads.
        case resample
    }

    public enum Pace: String, Codable, Sendable {
        /// Sound arrives as fast as a person speaks. All timings use this.
        case spoken
        /// Sound arrives as fast as Cadence takes it. Only for accuracy.
        case fast
    }

    public struct ClipFile: Codable, Sendable {
        public let id, path: String
        public init(id: String, path: String) {
            self.id = id
            self.path = path
        }
    }

    public var action: Action
    public var clips: [ClipFile] = []
    public var pace = Pace.spoken
    /// From letting go of the key until pressing it again, whether or not
    /// Cadence is done. Without it, each dictation finishes before the next.
    public var gapMs: Double?

    public init(_ action: Action, clips: [ClipFile] = [], pace: Pace = .spoken, gapMs: Double? = nil) {
        self.action = action
        self.clips = clips
        self.pace = pace
        self.gapMs = gapMs
    }
}

public struct WorkerReply: Codable, Sendable {
    public var dictations: [DictationTrace] = []
    public var resampling: [ResamplingTimes] = []
    public var problem: String?

    public init(dictations: [DictationTrace] = [], resampling: [ResamplingTimes] = [], problem: String? = nil) {
        self.dictations = dictations
        self.resampling = resampling
        self.problem = problem
    }
}

/// The work the app does on sound of one length, without a microphone.
public struct ResamplingTimes: Codable, Sendable {
    public let seconds: Double
    /// One reading of the ring and its conversion, every 30 ms of sound.
    public let pieceMedianMs, pieceMaxMs: Double
    /// All of them together, spread over the time the key is held.
    public let totalMs: Double
    /// Emptying the ring and the converter after release.
    public let drainMedianMs, drainMaxMs: Double
    public let repeats: Int

    public init(
        seconds: Double, pieceMedianMs: Double, pieceMaxMs: Double, totalMs: Double, drainMedianMs: Double,
        drainMaxMs: Double, repeats: Int
    ) {
        self.seconds = seconds
        self.pieceMedianMs = pieceMedianMs
        self.pieceMaxMs = pieceMaxMs
        self.totalMs = totalMs
        self.drainMedianMs = drainMedianMs
        self.drainMaxMs = drainMaxMs
        self.repeats = repeats
    }
}

/// What InsertTarget says after its text changed and was drawn.
public struct TargetReport: Codable, Sendable {
    public let visibleAt: Moment
    /// Everything in the field.
    public let text: String

    public init(visibleAt: Moment, text: String) {
        self.visibleAt = visibleAt
        self.text = text
    }
}
