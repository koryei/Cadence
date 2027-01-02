/// Decides where one phrase of Live Stream Mode ends and when the person is done.
///
/// A phrase is typed for good, so cutting too early costs accuracy: the engine
/// hears less of the sentence. Cutting too late makes the text lag behind.
public struct PhrasePolicy: Sendable, Equatable {
    /// How long a pause ends a phrase. People also pause in the middle of a sentence,
    /// and the engine then writes a full stop that can never be taken back. Measured in
    /// Measured: 0.3 seconds did that at most cuts.
    public var pauseLength = AudioFormat.sampleRate * 7 / 10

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

    /// A click or a breath is not a phrase. It stays with the words that follow, so
    /// nothing that might be a word is dropped from the middle of a text.
    ///
    /// - Parameter speechSamples: how much of the phrase was loud enough for speech.
    func endsPhrase(_ silence: SilenceTracker, speechSamples: Int) -> Bool {
        speechSamples >= shortestWord && silence.hasPauseWithoutSoftSounds(ofSamples: pauseLength)
    }

    /// - Parameter start: where the session began.
    func endsSession(_ silence: SilenceTracker, from start: Int) -> Bool {
        silence.sampleCount - max(silence.lastSpeechEnd ?? 0, start) >= silenceLimit
    }

    enum Verdict {
        case words
        /// Not typed, but it could have been a quiet word, so the recording is kept.
        case doubtful
        /// A stock phrase without a voice. Not typed, but the recording is kept.
        case invented
        /// Something was said and the engine has no words for it.
        case missing
        /// A sound too short for a word, and no words or impossible ones.
        case nothing
    }

    /// The engine invents words for clicks and breaths, often the same one over and
    /// over, and those would be typed. Only sounds too short for a word are suspected.
    func judge(_ transcript: Transcript, soundSamples: Int, speechSamples: Int) -> Verdict {
        let words = transcript.text.split(whereSeparator: \.isWhitespace)
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
        // Without any word, the rules below decide: a sound without words is a gap.
        if transcript.isInvented, !words.isEmpty { return .invented }
        guard speechSamples < shortestWord else { return words.isEmpty ? .missing : .words }
        if words.isEmpty { return .nothing }
        if Double(words.count) > 2 + AudioFormat.seconds(soundSamples) * fastestSpeech {
            return .nothing
        }
        return transcript.noSpeechProbability >= doubtfulProbability ? .doubtful : .words
    }
}
