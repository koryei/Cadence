/// What the floating pill shows.
public enum DictationState: Sendable, Equatable {
    /// `level` is the loudness from 0 to 1.
    case listening(level: Float)
    case processing
    case inserted
    /// Nothing was inserted, but the words or the recording are in history.
    case savedToHistoryOnly(SavedReason)
    case failed(FailureReason)

    /// True when this dictation is over and the next one can start.
    public var isFinal: Bool {
        switch self {
        case .listening, .processing: false
        case .inserted, .savedToHistoryOnly, .failed: true
        }
    }
}

public enum SavedReason: Sendable, Equatable {
    case insertionFailed(InsertionFailure)
    case cancelled
    case tooShort
    case noWords
}

public enum FailureReason: Sendable, Equatable {
    /// The recording is in history and can be retried.
    case notTranscribed
    /// Only silence was recorded, so there was nothing to keep.
    case noSpeech
    case microphoneUnavailable
    /// History could not be written. Audio already on disk is recovered at the
    /// next launch.
    case storageUnavailable
}
