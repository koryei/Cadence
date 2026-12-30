/// Everything known about one timed run. One of these is saved per run.
public struct RunRecord: Codable, Sendable {
    public enum Experiment: String, Codable, Sendable, CaseIterable {
        /// The engine process alone.
        case engineAlone
        /// From simulated key release until the text is readable in a field.
        case wholePath
    }

    public enum Phase: String, Codable, Sendable, CaseIterable {
        /// A never-used copy of the engine and model, as after installing.
        case first
        /// One unreported run that prepares the normal copy.
        case warmUp
        /// The main measurement: runs that follow each other closely.
        case warm
        /// Like `warm`, but after the computer has been idle for a few seconds.
        case afterPause
    }

    /// Time spent in each part of the whole path, in order.
    public struct Stages: Codable, Sendable {
        public let finishRecordingMs, engineMs, cleanupMs, historyMs, insertMs: Double

        public init(
            finishRecordingMs: Double, engineMs: Double, cleanupMs: Double, historyMs: Double, insertMs: Double
        ) {
            self.finishRecordingMs = finishRecordingMs
            self.engineMs = engineMs
            self.cleanupMs = cleanupMs
            self.historyMs = historyMs
            self.insertMs = insertMs
        }
    }

    public let experiment: Experiment
    public let phase: Phase
    public let engine, model, clip: String
    public let targetSeconds: Double
    public let round: Int
    /// Missing when the run failed.
    public var totalMs: Double?
    public var stages: Stages?
    public var engineStats: EngineStats?
    public var engineWallMs: Double?
    public var engineTextReadyMs: Double?
    public var peakResidentMB: Double?
    public var peakFootprintMB: Double?
    public var text: String?
    public var failure: String?

    public init(
        experiment: Experiment, phase: Phase, engine: String, model: String, clip: Clip, round: Int
    ) {
        self.experiment = experiment
        self.phase = phase
        self.engine = engine
        self.model = model
        self.clip = clip.id
        self.targetSeconds = clip.targetSeconds
        self.round = round
    }

    public mutating func note(_ result: EngineResult) {
        engineStats = result.stats
        engineWallMs = result.wallMs
        engineTextReadyMs = result.textReadyMs
        peakResidentMB = Double(result.peakResidentBytes) / 1_048_576
        peakFootprintMB = Double(result.peakFootprintBytes) / 1_048_576
        text = result.text
    }
}
