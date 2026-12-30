/// Decides when a pause is worth transcribing early.
///
/// A good draft makes the result almost instant. A bad one costs time: the
/// engine does one job at a time, so if the person speaks again and then lets
/// go, the final transcription waits for the useless draft to finish. These
/// numbers are starting points, to be tuned from measurements on a real Mac.
public struct DraftPolicy: Sendable, Equatable {
    /// Shorter pauses are usually just gaps between words.
    public var pauseLength = AudioFormat.sampleRate * 3 / 10
    /// Beyond this a draft takes long enough that a wasted one would be felt.
    public var longestRecording = AudioFormat.sampleRate * 60

    public init() {}

    /// - Parameter draftedSamples: how much the latest draft covers, or 0.
    public func shouldDraft(
        _ silence: SilenceTracker, draftedSamples: Int, draftInFlight: Bool
    ) -> Bool {
        guard !draftInFlight,
            silence.sampleCount <= longestRecording,
            silence.hasPause(ofSamples: pauseLength),
            let lastSpeechEnd = silence.lastSpeechEnd
        else { return false }
        // Without new speech, another draft would say the same thing.
        return lastSpeechEnd > draftedSamples
    }

    /// A draft may stand in for the whole recording only if nothing but certain
    /// silence came after it, and nothing about the draft itself is doubtful.
    public func canUse(
        _ draft: Transcript, coveringSamples: Int, of silence: SilenceTracker
    ) -> Bool {
        !draft.hitLimit && !draft.isBlank && silence.isOnlySilence(since: coveringSamples)
    }
}
