/// What became of several dictations in quick succession.
public struct BurstCheck: Codable, Equatable, Sendable {
    public let presses: Int
    /// Presses that never led to text, by position in the row.
    public let dropped: [Int]
    /// Dictations whose text fits another clip of the row better than its own.
    public let mixedUp: [Int]

    public var isClean: Bool { dropped.isEmpty && mixedUp.isEmpty }

    /// - Parameter transcripts: the true words of every clip, by name.
    public init(_ traces: [DictationTrace], transcripts: [String: String]) {
        presses = traces.count
        dropped = traces.indices.filter { traces[$0].visibleAt == nil }
        mixedUp = traces.indices.filter { index in
            guard let text = traces[index].heardText, let own = transcripts[traces[index].clip] else { return false }
            let ownErrors = WordErrorRate.compare(reference: own, hypothesis: text).rate
            return traces.contains { other in
                guard other.clip != traces[index].clip, let words = transcripts[other.clip] else { return false }
                return WordErrorRate.compare(reference: words, hypothesis: text).rate < ownErrors
            }
        }
    }
}
