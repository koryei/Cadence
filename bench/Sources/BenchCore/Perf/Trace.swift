import Dispatch

/// A moment on the clock that every program on this computer shares, in
/// nanoseconds. That lets two programs time different ends of the same event.
public typealias Moment = UInt64

public enum Clock {
    public static var now: Moment { DispatchTime.now().uptimeNanoseconds }
}

/// Times the app itself noted for one dictation, in milliseconds.
public struct AppTimings: Codable, Equatable, Sendable {
    public var finishRecording, transcribe, save, releaseToInserted: Double?
    public var usedDraft: Bool
    /// How many clauses the text was joined from. Missing if it was heard in one piece.
    public var clauses: Int?
    /// Seconds of sound that still had to be transcribed after the key was let go.
    public var soundLeft: Double?

    public init(
        finishRecording: Double? = nil, transcribe: Double? = nil, save: Double? = nil,
        releaseToInserted: Double? = nil, usedDraft: Bool = false, clauses: Int? = nil,
        soundLeft: Double? = nil
    ) {
        self.finishRecording = finishRecording
        self.transcribe = transcribe
        self.save = save
        self.releaseToInserted = releaseToInserted
        self.usedDraft = usedDraft
        self.clauses = clauses
        self.soundLeft = soundLeft
    }

    /// What was left to transcribe at the release, which decides how long it takes.
    public enum Rest: String, CaseIterable, Sendable {
        case nothing = "nothing left"
        case lastClause = "the last clause"
        case everything = "the whole recording"
    }
    public var rest: Rest { usedDraft ? .nothing : clauses == nil ? .everything : .lastClause }
}

/// Everything noted about one key press, whether or not it led to any text.
public struct DictationTrace: Codable, Equatable, Sendable {
    public struct EngineCall: Codable, Equatable, Sendable {
        public var startedAt: Moment
        public var endedAt: Moment?

        public init(startedAt: Moment, endedAt: Moment? = nil) {
            self.startedAt = startedAt
            self.endedAt = endedAt
        }
    }

    public let clip: String
    public var pressedAt: Moment = 0
    /// Missing if Cadence ignored the key press.
    public var microphoneStartedAt: Moment?
    /// The first engine process exists. Its model is not loaded yet.
    public var engineLaunchedAt: Moment?
    public var engineReadyAt: Moment?
    /// More than one means that an engine failed and was replaced.
    public var engineLaunches = 0
    public var releasedAt: Moment?
    /// Drafts and the final transcription.
    public var engineCalls: [EngineCall] = []
    public var cleanUpStartedAt, cleanUpEndedAt: Moment?
    public var insertStartedAt, insertEndedAt: Moment?
    /// The complete text is in the field and has been drawn.
    public var visibleAt: Moment?
    /// What the engine heard, before tidying. This is what gets scored.
    public var heardText: String?
    public var insertedText: String?
    public var app = AppTimings()
    public var problem: String?

    public init(clip: String) { self.clip = clip }
}

/// The parts of one dictation, in milliseconds. A missing part did not happen.
public struct StageTimes: Codable, Equatable, Sendable {
    /// Until the app's code asks the microphone to start. The microphone
    /// itself is played from a file, so its own start-up is not in here.
    public let pressToMicrophoneCode: Double?
    public let pressToEngineProcess: Double?
    public let pressToEngineReady: Double?
    /// From release until the last sound is written to the recording.
    public let releaseToAudioWritten: Double?
    /// Waiting for the final transcription, or for a draft still being made.
    public let transcribe: Double?
    public let cleanUp: Double?
    public let save: Double?
    public let insert: Double?
    /// From the engine's answer until the text is visible. If a draft was
    /// finished before the key was released, this starts at the release.
    public let engineFinishedToVisible: Double?
    /// The headline figure.
    public let releaseToVisible: Double?

    public init(_ trace: DictationTrace) {
        func between(_ start: Moment?, _ end: Moment?) -> Double? {
            guard let start, let end else { return nil }
            return (Double(end) - Double(start)) / 1_000_000
        }
        pressToMicrophoneCode = between(trace.pressedAt, trace.microphoneStartedAt)
        pressToEngineProcess = between(trace.pressedAt, trace.engineLaunchedAt)
        pressToEngineReady = between(trace.pressedAt, trace.engineReadyAt)
        releaseToAudioWritten = trace.app.finishRecording
        transcribe = trace.app.transcribe
        cleanUp = between(trace.cleanUpStartedAt, trace.cleanUpEndedAt)
        save = trace.app.save
        insert = between(trace.insertStartedAt, trace.insertEndedAt)
        let lastAnswer = trace.engineCalls.compactMap(\.endedAt).max()
        engineFinishedToVisible = between(
            trace.releasedAt.flatMap { released in lastAnswer.map { max(released, $0) } }, trace.visibleAt)
        releaseToVisible = between(trace.releasedAt, trace.visibleAt)
    }

    /// Names and values in the order they happen, for the report.
    public static let columns: [(name: String, value: @Sendable (StageTimes) -> Double?)] = [
        ("press → microphone code", { $0.pressToMicrophoneCode }),
        ("press → engine process", { $0.pressToEngineProcess }),
        ("press → engine ready", { $0.pressToEngineReady }),
        ("release → audio written", { $0.releaseToAudioWritten }),
        ("transcription", { $0.transcribe }),
        ("cleanup", { $0.cleanUp }),
        ("save", { $0.save }),
        ("insertion", { $0.insert }),
        ("engine finished → visible", { $0.engineFinishedToVisible }),
        ("release → visible", { $0.releaseToVisible }),
    ]
}
