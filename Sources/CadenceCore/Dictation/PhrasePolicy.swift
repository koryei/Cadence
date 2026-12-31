/// Decides where one phrase of Live Stream Mode ends and when the person is done.
///
/// A phrase is typed for good, so cutting too early costs accuracy: the engine
/// hears less of the sentence. Cutting too late makes the text lag behind.
public struct PhrasePolicy: Sendable, Equatable {
    /// The engine makes noticeably more mistakes on less sound than this.
    public var shortestPhrase = AudioFormat.sampleRate * 3 / 2
    /// How long a pause ends a phrase. People also pause in the middle of a sentence,
    /// and the engine then writes a full stop that can never be taken back. Measured in
    /// bench/results/live-stream-2026-12-30.md: 0.3 seconds did that at most cuts.
    public var pauseLength = AudioFormat.sampleRate * 7 / 10
    /// The engine hears 30 seconds at a time, so before that a short pause will do.
    public var longPhrase = AudioFormat.sampleRate * 25
    public var pauseInLongPhrase = AudioFormat.sampleRate * 3 / 10

    /// Silence that ends the session. Ending too early loses the next words,
    /// because the person speaks on to a microphone that is off. So this leaves
    /// time to think or look something up, and it is what Apple's own dictation
    /// does. It is still short enough that a forgotten session soon ends.
    public var silenceLimit = AudioFormat.sampleRate * 30

    /// Whisper's own limit for "nobody spoke". It is only believed for sounds
    /// that are also too short to be a word, such as the click of a key.
    public var doubtfulProbability = 0.6
    public var shortestWord = AudioFormat.sampleRate * 3 / 10
    /// Words in a second. Nobody dictates faster than this.
    public var fastestSpeech = 8.0

    public init() {}

    /// - Parameter start: where the phrase begins.
    func endsPhrase(_ silence: SilenceTracker, from start: Int) -> Bool {
        guard let lastSpeechEnd = silence.lastSpeechEnd, lastSpeechEnd > start else { return false }
        let length = silence.sampleCount - start
        return length >= shortestPhrase
            && silence.hasPause(ofSamples: length < longPhrase ? pauseLength : pauseInLongPhrase)
    }

    /// - Parameter start: where the session began.
    func endsSession(_ silence: SilenceTracker, from start: Int) -> Bool {
        silence.sampleCount - max(silence.lastSpeechEnd ?? 0, start) >= silenceLimit
    }

    enum Verdict {
        case words
        /// Not typed, but it could have been a quiet word, so the recording is kept.
        case doubtful
        /// Certainly made up by the engine.
        case nothing
    }

    /// The engine invents words for clicks and breaths, often the same one over and
    /// over, and those would be typed. Only sounds too short for a word are suspected.
    func judge(_ transcript: Transcript, soundSamples: Int, speechSamples: Int) -> Verdict {
        let words = transcript.text.split(whereSeparator: \.isWhitespace)
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
        if words.isEmpty { return .nothing }
        guard speechSamples < shortestWord else { return .words }
        if Double(words.count) > 2 + AudioFormat.seconds(soundSamples) * fastestSpeech {
            return .nothing
        }
        return transcript.noSpeechProbability >= doubtfulProbability ? .doubtful : .words
    }
}
