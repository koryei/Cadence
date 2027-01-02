/// What the text of a clause says about the cut next to it. The session cannot judge
/// language itself, so the app supplies this.
public struct ClauseRules: Sendable {
    /// False if the sentence is clearly unfinished, so that the next words belong to it.
    public var mayEnd: @Sendable (_ text: String) -> Bool
    /// Puts two neighbouring texts together, or gives nil if the cut between them may
    /// have changed what they say.
    public var join: @Sendable (_ before: String, _ next: String) -> String?

    public init(
        mayEnd: @escaping @Sendable (_ text: String) -> Bool,
        join: @escaping @Sendable (_ before: String, _ next: String) -> String?
    ) {
        self.mayEnd = mayEnd
        self.join = join
    }
}

/// The part of a dictation that was transcribed while the person was still speaking.
///
/// At every pause, the sound since the last cut is transcribed. If the person speaks on,
/// that piece becomes a finished clause, and only what comes after it is left to do. So
/// the wait after the key is let go depends on the last clause, not on the whole dictation.
///
/// Every sample belongs to exactly one clause: the next one begins where the one before
/// it ends. A cut that looks wrong in any way is taken back, and the sound on both sides
/// of it is heard again in one piece.
struct Clauses {
    struct Clause {
        /// In samples of the recording.
        let start: Int
        let end: Int
        /// How much loud sound there had been by the end, since the key press.
        let speechAtEnd: Int
        /// The sound was cut in a real pause, so no word can have been split.
        let endsInPause: Bool
        let transcript: Transcript
    }

    /// In order and without gaps, from the beginning of the recording.
    private(set) var finished: [Clause] = []
    /// The newest piece. It only becomes a finished clause once more is said.
    private(set) var latest: Clause?

    /// Up to where the sound needs no further look, unless something new is said.
    var end: Int { latest?.end ?? openStart }
    /// Where the sound begins that belongs to no finished clause.
    private var openStart: Int { finished.last?.end ?? 0 }

    /// - Parameter rules: nil to hear everything in one piece.
    mutating func add(_ clause: Clause, rules: ClauseRules?) {
        if let before = finished.last,
            rules?.join(before.transcript.text, clause.transcript.text) == nil
        {
            // Something may span the pause, such as a number. Both are heard again together.
            finished.removeLast()
            latest = nil
        } else {
            latest = clause
        }
    }

    /// Call when more was said. Decides which cuts to trust.
    ///
    /// - Returns: where the next piece to transcribe begins. 0 is the whole recording.
    mutating func beginNext(
        speechSamples: Int, policy: DraftPolicy, rules: ClauseRules?
    ) -> Int {
        if let rules, let latest, latest.endsInPause, policy.isPlausible(latest),
            rules.mayEnd(latest.transcript.text)
        {
            finished.append(latest)
        }
        latest = nil
        // A word on its own is easily misheard. It is heard together with what came before.
        while let last = finished.last, speechSamples - last.speechAtEnd < policy.shortestClause {
            finished.removeLast()
        }
        return openStart
    }

    /// Everything up to the end of the newest piece, or nil if a cut is doubtful.
    func joined(_ rules: ClauseRules?) -> Transcript? {
        let all = finished + (latest.map { [$0] } ?? [])
        guard var result = all.first?.transcript else { return nil }
        for clause in all.dropFirst() {
            guard let text = rules?.join(result.text, clause.transcript.text) else { return nil }
            result = Transcript(
                text: text,
                noSpeechProbability: min(
                    result.noSpeechProbability, clause.transcript.noSpeechProbability))
        }
        return result
    }
}
