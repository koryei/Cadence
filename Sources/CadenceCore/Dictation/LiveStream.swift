import Foundation

/// One Live Stream Mode session: cuts the sound into phrases and keeps track of
/// which words are written, typed or still waiting. Used only inside the session.
///
/// The words follow two rules. What was typed is never changed, and nothing is typed
/// past a gap: if a phrase cannot be typed, the ones after it wait behind it. A text
/// that stops is noticed at once, while one missing word in the middle is not.
final class LiveStream {
    struct Phrase: Sendable {
        let url: URL
        let sampleCount: Int
        let speechSamples: Int
    }

    /// Phrases in the order they were spoken, for the one task that types them.
    let phrases: AsyncStream<Phrase>
    private let queue: AsyncStream<Phrase>.Continuation
    var typing: Task<Void, Never>?

    // MARK: Sound

    /// Sound that is not part of a finished phrase. This is all that stays in memory.
    private var audio: [Int16]
    /// Where `audio` begins and where the session began, in samples.
    private var start = 0
    private let sessionStart: Int
    private var speechBefore = 0
    private var phraseCount = 0
    private let policy: PhrasePolicy
    private let phraseURL: (Int) -> URL

    // MARK: Words

    /// What the engine heard, before tidying.
    private(set) var original = ""
    /// Everything that is or should be at the cursor.
    private(set) var text = ""
    /// The end of `text` that was not typed yet.
    private(set) var waiting = ""
    /// Why the latest attempt to type failed. Nil once everything is typed.
    private(set) var notTyped: InsertionFailure?
    /// The text may or may not have arrived, so nothing more is typed.
    private(set) var isTypingOver = false
    /// Some sound has no text. The recording is needed to get it back.
    private(set) var gap: String?
    /// Some words may be missing from the text, so the recording is kept.
    private(set) var mayMissWords = false

    /// - Parameter audio: everything since the first press of the key.
    init(audio: [Int16], policy: PhrasePolicy, phraseURL: @escaping (Int) -> URL) {
        self.audio = audio
        sessionStart = audio.count
        self.policy = policy
        self.phraseURL = phraseURL
        (phrases, queue) = AsyncStream.makeStream()
    }

    // MARK: - From sound to phrases

    /// Call after `silence` has heard the same samples.
    func hear(_ samples: [Int16], _ silence: inout SilenceTracker) {
        audio += samples
        if policy.endsPhrase(silence, from: start) {
            // If the disk is full, the sound stays here and is tried again.
            if (try? cut(silence)) != nil { silence.forget(before: start) }
        } else {
            dropLeadingSilence(silence)
        }
    }

    func isOver(_ silence: SilenceTracker) -> Bool {
        policy.endsSession(silence, from: sessionStart)
    }

    /// No more sound will come. Whatever is left becomes the last phrase, unless it
    /// is certainly silent.
    func finish(_ silence: SilenceTracker) {
        if !silence.isOnlySilence(since: start) {
            do { try cut(silence) } catch { noteGap("\(error)") }
        }
        queue.finish()
    }

    private func cut(_ silence: SilenceTracker) throws {
        phraseCount += 1
        let file = try RecordingFile(creating: phraseURL(phraseCount))
        try file.append(audio)
        try file.finish()
        queue.yield(
            Phrase(
                url: file.url, sampleCount: audio.count,
                speechSamples: silence.speechSampleCount - speechBefore))
        start += audio.count
        speechBefore = silence.speechSampleCount
        audio = []
    }

    /// A long pause before a phrase takes memory and makes the engine invent words.
    private func dropLeadingSilence(_ silence: SilenceTracker) {
        let kept = AudioFormat.sampleRate * 3 / 10
        guard audio.count > AudioFormat.sampleRate, silence.isOnlySilence(since: start) else {
            return
        }
        start += audio.count - kept
        audio.removeFirst(audio.count - kept)
    }

    // MARK: - From text to the cursor

    func add(original: String, text piece: String, hitLimit: Bool) {
        self.original += (self.original.isEmpty ? "" : " ") + original
        text += piece
        waiting += piece
        if hitLimit { mayMissWords = true }
    }

    /// False for sounds that are not speech. If that is not certain, it is noted.
    func hasWords(_ transcript: Transcript, in phrase: Phrase) -> Bool {
        let verdict = policy.judge(
            transcript, soundSamples: phrase.sampleCount, speechSamples: phrase.speechSamples)
        if verdict == .doubtful { mayMissWords = true }
        return verdict == .words
    }

    var hasTextToType: Bool { !waiting.isEmpty && !isTypingOver }

    func noteTyping(_ result: PhraseResult) {
        switch result {
        case .inserted: (waiting, notTyped) = ("", nil)
        case .notSent(let reason): notTyped = reason
        case .uncertain(let reason): (notTyped, isTypingOver) = (reason, true)
        }
    }

    func noteGap(_ reason: String) { gap = gap ?? reason }
}
