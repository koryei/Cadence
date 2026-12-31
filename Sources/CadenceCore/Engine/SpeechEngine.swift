import Foundation

/// One running speech engine. It is started for a dictation and stopped after
/// it, so that no speech model stays in memory while Cadence is idle.
public protocol SpeechEngine: AnyObject, Sendable {
    /// Returns once the model is loaded.
    func waitUntilReady() async throws
    /// Transcribes one WAV file. If the timeout passes, the engine is stopped.
    func transcribe(_ recording: URL, timeout: Duration) async throws -> Transcript
    /// Gives an idle engine a little work, so that it stays quick. Returns at
    /// once, and nothing is reported if it cannot be done.
    func keepWarm(count: Int)
    /// Ends the engine at once. Requests still waiting fail. Safe to repeat.
    func stop()
}

extension SpeechEngine {
    public func keepWarm(count: Int) {}
}

public struct Transcript: Sendable, Equatable {
    public var text: String
    /// How likely the engine thinks it is that nobody spoke, from 0 to 1.
    public var noSpeechProbability: Double
    /// The engine reached its length limit, so the end may be missing.
    public var hitLimit: Bool

    public init(text: String, noSpeechProbability: Double = 0, hitLimit: Bool = false) {
        self.text = text
        self.noSpeechProbability = noSpeechProbability
        self.hitLimit = hitLimit
    }

    var isBlank: Bool { text.isBlank }

    /// True when the engine is so sure nobody spoke that its text cannot be
    /// words it heard.
    ///
    /// The engine drops a window of its own accord, but only when it is unsure
    /// of the words as well: `src/lanes.blood` throws a window away on
    /// `no_speech > 0.6 && avg_logprob < -1`. Asked to transcribe room noise,
    /// it can answer "Thank you." with high confidence, and that confidence is
    /// what its own rule lets through. So the app keeps a second opinion.
    /// Nothing is inserted, and the recording stays in history either way.
    var isPhantom: Bool { noSpeechProbability >= Self.phantomLimit }

    /// The engine's own limit on the speech (`0.6`, in `src/lanes.blood`), so
    /// that the two agree on what doubt means.
    static let phantomLimit = 0.6
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

public enum EngineError: Error, Equatable, CustomStringConvertible {
    case exited
    case timedOut
    case stopped
    case badOutput
    case unsupportedPath
    case reported(String)

    public var description: String {
        switch self {
        case .exited: "The speech engine closed unexpectedly."
        case .timedOut: "The speech engine took too long."
        case .stopped: "The speech engine was stopped."
        case .badOutput: "The speech engine sent something Cadence could not read."
        case .unsupportedPath: "The recording's location cannot be sent to the speech engine."
        case .reported(let message): "The speech engine reported a problem: \(message)"
        }
    }
}
