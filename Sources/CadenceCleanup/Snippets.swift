/// A short spoken phrase that stands for longer text.
public struct Snippet: Codable, Sendable, Equatable {
    public let trigger: String
    /// Inserted exactly as given, including spaces and line breaks.
    public let expansion: String

    /// Spaces around the trigger are dropped.
    public init(trigger: String, expansion: String) throws {
        self.trigger = trigger.trimmed
        self.expansion = expansion

        guard Phrase(trigger) != nil else { throw VocabularyError.emptyTrigger }
        guard !expansion.trimmed.isEmpty else {
            throw VocabularyError.emptyExpansion(trigger: self.trigger)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            trigger: container.decode(String.self, forKey: .trigger),
            expansion: container.decode(String.self, forKey: .expansion))
    }
}

/// The person's snippets, checked for conflicts and ready for fast lookup.
/// Create it when the snippets change and reuse it for every dictation.
public struct SnippetCollection: Codable, Sendable, Equatable {
    public static let empty = SnippetCollection()

    public let snippets: [Snippet]
    private let expansions: [Phrase: String]

    private init() {
        snippets = []
        expansions = [:]
    }

    public init(_ snippets: [Snippet]) throws {
        var expansions: [Phrase: String] = [:]
        for snippet in snippets {
            guard let phrase = Phrase(snippet.trigger) else { throw VocabularyError.emptyTrigger }
            guard expansions.updateValue(snippet.expansion, forKey: phrase) == nil else {
                throw VocabularyError.duplicateTrigger(snippet.trigger)
            }
        }
        self.snippets = snippets
        self.expansions = expansions
    }

    public init(from decoder: any Decoder) throws {
        try self.init([Snippet](from: decoder))
    }

    public func encode(to encoder: any Encoder) throws {
        try snippets.encode(to: encoder)
    }

    /// Expands a trigger only when it is the whole dictation, or a sentence or
    /// line of its own. A trigger inside a longer sentence is ordinary speech.
    ///
    /// Beside other text, questions and their answers are left alone too:
    /// "What did you forget? My address." is conversation, not a request.
    public func expand(in text: String) -> String {
        guard !expansions.isEmpty else { return text }
        if let expansion = expansion(for: text[...]) { return expansion }

        var result = ""
        var copiedUpTo = text.startIndex
        var followsQuestion = false

        for sentence in Self.sentences(in: text) {
            let isQuestion = sentence.reversed().prefix { "?!".contains($0) }.contains("?")
            if !isQuestion, !followsQuestion, let expansion = expansion(for: sentence) {
                result += text[copiedUpTo..<sentence.startIndex]
                result += expansion
                copiedUpTo = sentence.endIndex
            }
            followsQuestion = isQuestion
        }
        return result + text[copiedUpTo...]
    }

    private func expansion(for sentence: Substring) -> String? {
        Phrase(String(sentence)).flatMap { expansions[$0] }
    }

    /// Splits where a sentence certainly ends, and at line breaks.
    private static func sentences(in text: String) -> [Substring] {
        var sentences: [Substring] = []
        var start: String.Index?
        var end = text.startIndex

        for word in text.split(whereSeparator: \.isWhitespace) {
            if let sentenceStart = start, text[end..<word.startIndex].contains(where: \.isNewline) {
                sentences.append(text[sentenceStart..<end])
                start = nil
            }
            let sentenceStart = start ?? word.startIndex
            end = word.endIndex
            start = sentenceStart

            if Word(text: String(word), lineBreaksBefore: "").clearlyEndsSentence {
                sentences.append(text[sentenceStart..<end])
                start = nil
            }
        }
        if let start { sentences.append(text[start..<end]) }
        return sentences
    }
}
