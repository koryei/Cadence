import Foundation

/// One running speech engine. It is started for a dictation and stopped after
/// it, so that no speech model stays in memory while Cadence is idle.
public protocol SpeechEngine: AnyObject, Sendable {
    /// Whether its model may be asked for a dictation clause by clause. See `Clauses`.
    var hearsClauses: Bool { get }
    /// Returns once the model is loaded.
    func waitUntilReady() async throws
    /// Transcribes one WAV file. If the timeout passes, the engine is stopped.
    func transcribe(_ recording: URL, timeout: Duration) async throws -> Transcript
    /// Like `transcribe`, for an answer that may turn out to be useless. Ask for nothing
    /// else until it has answered or failed: the engine takes any new request as a sign that
    /// nobody wants the draft any more.
    func draft(_ recording: URL, timeout: Duration) async throws -> Transcript
    /// Makes a running draft fail soon, so that the engine is free. Harmless without one.
    func abandonDraft()
    /// Gives an idle engine a little work, so that it stays quick. Returns at once, and
    /// nothing is reported if it cannot be done.
    func keepWarm()
    /// Ends the engine at once. Requests still waiting fail. Safe to repeat.
    func stop()
}

public struct Transcript: Sendable, Equatable {
    public var text: String
    /// How likely the engine thinks it is that nobody spoke, from 0 to 1.
    public var noSpeechProbability: Double
    /// The engine reached its length limit, so the end may be missing.
    public var hitLimit: Bool
    /// The text is what the model writes when nobody spoke, and no voice was heard.
    /// See `checked(against:)`.
    private(set) var isInvented = false

    public init(text: String, noSpeechProbability: Double = 0, hitLimit: Bool = false) {
        self.text = text
        self.noSpeechProbability = noSpeechProbability
        self.hitLimit = hitLimit
    }

    var isBlank: Bool { text.isBlank }

    /// True when the text cannot be words the engine heard: either it is so sure
    /// that nobody spoke, or the recording says so (`isInvented`).
    ///
    /// The engine drops a window of its own accord, but only when it is unsure
    /// of the words as well: `src/lanes.blood` throws a window away on
    /// `no_speech > 0.6 && avg_logprob < -1`. Asked to transcribe room noise,
    /// it can answer "Thank you." with high confidence, and that confidence is
    /// what its own rule lets through. So the app keeps a second opinion.
    /// Nothing is inserted, and the recording stays in history either way.
    var isPhantom: Bool { isInvented || noSpeechProbability >= Self.phantomLimit }

    /// The engine's own limit on the speech (`0.6`, in `src/lanes.blood`), so
    /// that the two agree on what doubt means.
    static let phantomLimit = 0.6

    /// `large-v3-turbo` is always sure that somebody spoke, so its probability says
    /// nothing. For silence and noise it writes one of a few stock phrases instead. Such
    /// a phrase is believed only if there is a voice in the recording.
    ///
    /// Any other text is believed without looking, so a voice too quiet to be
    /// recognised here still gets its words. Somebody who whispers just "Thank you"
    /// finds the recording in history.
    func checked(against recording: URL) async -> Transcript {
        guard isStockPhrase else { return self }
        // Away from the session, because a dropped file can last for hours.
        let hearsVoice = await Task.detached(priority: .userInitiated) {
            // If in doubt, the words count.
            (try? VoiceCheck.hearsVoice(in: recording)) ?? true
        }.value
        var checked = self
        checked.isInvented = !hearsVoice
        return checked
    }

    /// Nothing but phrases, or marks without any word, that the model is known to make up.
    /// An empty answer is not one of them: that is the engine saying it found no words.
    var isStockPhrase: Bool {
        !isBlank && text.lowercased()
            .split { ".!?,…\n".contains($0) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
            .allSatisfy(Self.stockPhrases.contains)
    }

    /// The first four are what turbo wrote for 75 of 78 recordings of noise, often several
    /// times over. It wrote "Oh god" for a silent press on a real Mac. The others are well
    /// known from Whisper models.
    private static let stockPhrases: Set = [
        "thank you", "you", "oh", "ah", "oh god", "thank you for watching", "thanks for watching",
    ]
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
