/// A name or term the person wants spelled their way.
public struct DictionaryEntry: Codable, Sendable, Equatable {
    /// The correct spelling, used exactly as given.
    public let written: String
    /// Other ways the engine may hear it, such as "corey eye" for "Koryei".
    /// The correct spelling is recognised too, so it need not be listed. The
    /// exception is an acronym that is also an everyday word: an entry for "US"
    /// must not turn "tell us" into "tell US" unless "us" is listed here.
    public let heardAs: [String]
    /// Cadence learned this from a correction; the person did not type it in.
    public let isLearned: Bool

    /// Spaces around each form are dropped.
    public init(written: String, heardAs: [String] = [], isLearned: Bool = false) throws {
        self.written = written.trimmed
        self.heardAs = heardAs.map(\.trimmed)
        self.isLearned = isLearned

        guard !self.written.isEmpty else { throw VocabularyError.emptySpelling }
        guard self.heardAs.allSatisfy({ Phrase($0) != nil }) else {
            throw VocabularyError.emptyHeardForm(written: self.written)
        }
    }

    /// Every form that should be replaced by the correct spelling.
    fileprivate var recognisedForms: [String] {
        let isAcronym = written == written.uppercased()
        let isEverydayWord = Vocabulary.wordsSharedWithAcronyms.contains(written.lowercased())
        return isAcronym && isEverydayWord ? heardAs : [written] + heardAs
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            written: container.decode(String.self, forKey: .written),
            heardAs: container.decodeIfPresent([String].self, forKey: .heardAs) ?? [],
            isLearned: container.decodeIfPresent(Bool.self, forKey: .isLearned) ?? false)
    }
}

/// The person's own spellings, checked for conflicts and ready for fast lookup.
/// Create it when the entries change and reuse it for every dictation.
public struct PersonalDictionary: Codable, Sendable, Equatable {
    public static let empty = PersonalDictionary()

    public let entries: [DictionaryEntry]

    private let spellings: [Phrase: String]
    /// The lengths worth trying after each first word, longest first, so that
    /// "New York Times" wins over "New York". This keeps lookups quick even when
    /// many entries start with the same word.
    private let lengths: [String: [Int]]

    private init() {
        entries = []
        spellings = [:]
        lengths = [:]
    }

    public init(_ entries: [DictionaryEntry]) throws {
        var owners: [Phrase: Int] = [:]
        for (index, entry) in entries.enumerated() {
            for form in entry.recognisedForms.compactMap({ Phrase($0) }) {
                // Repeats inside one entry are harmless; between entries they
                // would leave it unclear which spelling to use.
                if let owner = owners[form], owner != index {
                    throw VocabularyError.duplicateDictionaryForm(
                        form.keys.joined(), entries[owner].written, entry.written)
                }
                owners[form] = index
            }
        }

        self.entries = entries
        spellings = owners.mapValues { entries[$0].written }
        lengths = Dictionary(grouping: owners.keys, by: { $0.keys[0] })
            .mapValues { Set($0.map(\.keys.count)).sorted(by: >) }
    }

    public init(from decoder: any Decoder) throws {
        try self.init([DictionaryEntry](from: decoder))
    }

    public func encode(to encoder: any Encoder) throws {
        try entries.encode(to: encoder)
    }

    /// Replaces whole words and phrases in one pass, so that a replacement is
    /// never itself replaced.
    public func apply(to text: String) -> String {
        guard !spellings.isEmpty else { return text }
        let tokens = Token.split(text)
        var result = ""
        var index = 0

        while index < tokens.count {
            guard let match = replacement(at: index, in: tokens) else {
                result += tokens[index].text
                index += 1
                continue
            }
            result += match.written
            index += match.length

            // "Yahoo!" already ends with the mark in "I use yahoo!".
            if index < tokens.count, tokens[index].key.isSentenceMark,
                match.written.hasSuffix(tokens[index].key)
            {
                index += 1
            }
        }
        return result
    }

    private func replacement(
        at start: Int, in tokens: [Token]
    ) -> (written: String, length: Int)? {
        for length in lengths[tokens[start].key] ?? [] where start + length <= tokens.count {
            let range = start..<(start + length)
            if let written = spellings[Phrase(tokens[range])],
                Self.standsAlone(range, in: tokens)
            {
                return (written, length)
            }
        }
        return nil
    }

    /// False inside a longer word or an address: an entry for "Koryei" must not
    /// alter "koryei.com", and one for ".NET" must not alter "example.net".
    private static func standsAlone(_ range: Range<Int>, in tokens: [Token]) -> Bool {
        func isWordLike(_ index: Int) -> Bool {
            tokens.indices.contains(index) && tokens[index].isWordLike
        }
        func isConnector(_ index: Int) -> Bool {
            tokens.indices.contains(index) && tokens[index].isConnector
        }
        let first = range.lowerBound
        let last = range.upperBound - 1

        if !isWordLike(first), isWordLike(first - 1) { return false }
        if !isWordLike(last), isWordLike(last + 1) { return false }
        if isConnector(first - 1), isWordLike(first - 2) { return false }
        if isConnector(last + 1), isWordLike(last + 2) { return false }
        return true
    }
}
