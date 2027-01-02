import Foundation

/// One dictation, stored as its own small file.
public struct HistoryEntry: Codable, Sendable, Equatable, Identifiable {
    public enum Outcome: String, Codable, Sendable {
        /// The text reached the cursor.
        case inserted
        /// The text is here, but it was not inserted, or that is not confirmed.
        case saved
        /// The user cancelled. The recording or text is kept for recovery.
        case cancelled
        /// Something was heard, but the engine found no words in it, or it was too
        /// quiet to ask the engine.
        case noWords
        /// Too short to be a word, but not certainly silent.
        case tooShort
        /// Transcription failed or was interrupted. The recording is kept.
        case notTranscribed
    }

    public let id: UUID
    public var date: Date
    /// Length of the recording in seconds.
    public var duration: Double
    public var outcome: Outcome
    /// The tidied text, which is what gets inserted or copied.
    public var text: String?
    /// What the engine heard, before tidying. Kept because tidying removes words.
    public var originalText: String?
    /// What the person cleared by saying "start over". It never reached the cursor.
    public var discardedText: String?
    /// The engine reached its limit, so words may be missing at the end.
    public var mayBeIncomplete = false
    /// What went wrong, in plain language.
    public var detail: String?
    public var timings = StageTimings()

    public init(id: UUID, date: Date, duration: Double, outcome: Outcome) {
        self.id = id
        self.date = date
        self.duration = duration
        self.outcome = outcome
    }

    /// The recording is the only full copy of the words until there is a
    /// complete transcript, so until then it stays for as long as its entry.
    /// It also stays if words were cleared by voice, in case that was a mistake.
    public var needsRecording: Bool { text == nil || mayBeIncomplete || discardedText != nil }
}

/// How long each step took, in seconds. Stored only in local history.
public struct StageTimings: Codable, Sendable, Equatable {
    /// From key press until the engine had loaded its model.
    public var engineReady: Double?
    /// From key release until the recording file was complete.
    public var finishRecording: Double?
    /// Waiting for the draft or the full transcription after that.
    public var transcribe: Double?
    public var cleanUp: Double?
    public var save: Double?
    public var insert: Double?
    /// From key release until the inserter reported back: goal 1 in GOALS.md.
    public var releaseToInserted: Double?
    /// Nothing was left to transcribe after the key was let go.
    public var usedDraft = false
    /// How many separately transcribed clauses the text was joined from.
    public var clauses: Int?
    /// Seconds of sound that still had to be transcribed after the key was let go.
    public var soundLeft: Double?

    public init() {}
}
