/// Decides when a pause is worth transcribing early.
///
/// A good draft makes the result almost instant. A bad one costs time: the
/// engine does one job at a time, so if the person speaks again and then lets
/// go, the final transcription waits for the useless draft to finish. These
/// numbers are starting points, to be tuned from measurements on a real Mac.
///
/// It also decides which early pieces may stay as finished clauses. See `Clauses`.
public struct DraftPolicy: Sendable, Equatable {
    /// Shorter pauses are usually just gaps between words.
    public var pauseLength = AudioFormat.sampleRate * 3 / 10
    /// A longer piece takes long enough that a wasted draft would be felt.
    public var longestPiece = AudioFormat.sampleRate * 60

    /// A piece this long is not transcribed again together with what follows. More would
    /// hardly help the model, and the engine could still be busy with it at the release.
    public var enoughContext = AudioFormat.sampleRate * 10
    /// With less loud sound than this, a clause is too short to be heard well on its own.
    public var shortestClause = AudioFormat.sampleRate * 5 / 10
    /// Words in a second. Nobody dictates faster, so more of them are made up.
    public var fastestSpeech = 8.0
    /// So many words in a row that come twice are taken for an invention.
    public var repeatedWords = 5

    public init() {}

    /// - Parameter draftedSamples: up to where the latest draft reaches, or 0.
    public func shouldDraft(
        _ silence: SilenceTracker, draftedSamples: Int, draftInFlight: Bool
    ) -> Bool {
        guard !draftInFlight,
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

    /// Nothing about the piece suggests that words are missing or made up.
    func isPlausible(_ clause: Clauses.Clause) -> Bool {
        let transcript = clause.transcript
        let words = transcript.text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }
        let seconds = AudioFormat.seconds(clause.end - clause.start)
        return !transcript.hitLimit && !transcript.isBlank && !transcript.isPhantom
            && Double(words.count) <= 2 + seconds * fastestSpeech
            && !repeatsItself(words) && !endsInARepeat(words)
    }

    /// "... forms of men and men." The model expects a sentence to go on. At a pause in the
    /// middle of one it may fill the silence with the last words again, and a full stop.
    /// Someone who really says "again and again" only waits longer.
    private func endsInARepeat(_ words: [Substring]) -> Bool {
        (1...3).contains { length in
            // Next to each other, or with one word such as "and" in between.
            [0, 1].contains { between in
                let start = words.count - 2 * length - between
                return start >= 0
                    && words[start..<start + length].elementsEqual(words.suffix(length))
            }
        }
    }

    /// After a pause in the middle of a sentence, the model may make up the rest of it from
    /// a sentence it heard before. Someone who really says it twice only waits longer.
    private func repeatsItself(_ words: [Substring]) -> Bool {
        var seen: Set<ArraySlice<Substring>> = []
        return words.indices.dropLast(repeatedWords - 1).contains {
            !seen.insert(words[$0..<$0 + repeatedWords]).inserted
        }
    }
}
