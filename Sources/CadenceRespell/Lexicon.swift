import Foundation

/// One name we want written a particular way, and the words the model is
/// known to produce instead of it.
public struct LexiconEntry: Hashable, Sendable {
    /// The spelling that goes into the text, such as "GitHub" or "Tailscale".
    public let spelling: String

    /// Other spellings of the same name that we also accept and rewrite, such
    /// as "git hub" for GitHub. Anything the model is known to write instead.
    public let heardAs: [String]

    /// The words that make the name the likely reading. Empty for a name whose
    /// sound cannot be mistaken for ordinary English; see `needsContext`.
    public let contextWords: Set<String>

    public init(spelling: String, heardAs: [String] = [], contextWords: Set<String> = []) {
        self.spelling = spelling
        self.heardAs = heardAs
        self.contextWords = contextWords
    }

    /// Whether this name sounds like ordinary English and so may only be
    /// written when the sentence shows it is the name.
    ///
    /// "Mark", "will" and "grace" are all everyday words. "Tailscale",
    /// "Kubernetes" and "Postgres" are not, so their sound alone is evidence.
    /// This is a property of the entry rather than of the matcher, because it
    /// can only be decided by someone who knows English, and it is a decision
    /// about data, so it belongs in the data file.
    public var needsContext: Bool { !contextWords.isEmpty }

    /// Every spelling this entry should be written as, starting with the one we
    /// want.
    var forms: [String] { [spelling] + heardAs }
}

/// Why a data file could not be read. Every message names the line, so a
/// mistake in the list can be found without reading Swift.
public enum LexiconError: Error, Equatable, CustomStringConvertible {
    case noEntries
    case lineWithoutSpelling(Int)
    case formWithoutLetters(String)

    public var description: String {
        switch self {
        case .noEntries:
            "the name list is empty"
        case .lineWithoutSpelling(let line):
            "line \(line) of the name list has no spelling in its first column"
        case .formWithoutLetters(let text):
            "the name list has no letters in \"\(text)\""
        }
    }
}

/// The names that may be respelled, indexed by sound so that finding one is a
/// hash lookup rather than a walk through the list.
///
/// Building a lexicon precomputes every phonetic key once. Building it costs
/// about a millisecond, so it is meant to happen once, when the app starts, and
/// never inside a dictation.
public struct Lexicon: Sendable {
    public let entries: [LexiconEntry]

    /// How many words a name may be made of. Spans longer than this are never
    /// considered, so a three-word name is only a cost if the list has one.
    public let maximumWords: Int

    /// The letters in the longest accepted form. A span with more letters than
    /// this, plus the one-letter tolerance, cannot be a name, so it needs no
    /// lookup at all.
    public let longestFormLetters: Int

    /// Sound to the spellings that answer to it. Keyed by either pronunciation,
    /// so a word is found whichever way it was said.
    private let index: [UInt64: [Sighting]]

    /// A spelling that answers to one key, and the letters it is made of.
    struct Sighting: Sendable, Hashable {
        let entry: Int
        /// The form's letters, lower case. They decide whether a span in the
        /// text is the right size to be this name, and whether a final "s" was
        /// left off or added.
        let letters: String
    }

    public init(entries: [LexiconEntry]) throws {
        guard !entries.isEmpty else { throw LexiconError.noEntries }
        var index: [UInt64: [Sighting]] = [:]
        var maximumWords = 1
        var longestFormLetters = 0
        for (number, entry) in entries.enumerated() {
            maximumWords = max(maximumWords, entry.forms.map(\.words).max() ?? 1)
            for form in entry.forms {
                let letters = form.filter { $0.isLetter || $0.isNumber }
                guard !letters.isEmpty else { throw LexiconError.formWithoutLetters(form) }
                longestFormLetters = max(longestFormLetters, letters.count)
                let sighting = Sighting(entry: number, letters: letters.lowercased())
                for key in DoubleMetaphone.key(of: form).values {
                    index[key, default: []].append(sighting)
                }
            }
        }
        self.entries = entries
        self.index = index
        self.maximumWords = maximumWords
        self.longestFormLetters = longestFormLetters
    }

    public init(text: String) throws {
        try self.init(entries: Lexicon.entries(in: text))
    }
    /// The list that ships with the app, read from the data file once.
    public static func bundled() throws -> Lexicon {
        guard
            let path = Bundle.module.url(forResource: "proper-nouns", withExtension: "txt"),
            let text = try? String(contentsOf: path, encoding: .utf8)
        else {
            throw LexiconError.noEntries
        }
        return try Lexicon(text: text)
    }

    /// The spellings that sound like the letters given.
    func sightings(of letters: String) -> [Sighting] {
        sightings(ofSound: DoubleMetaphone.key(of: letters))
    }

    /// The same, for sounds already worked out.
    func sightings(ofSound key: PhoneticKey) -> [Sighting] {
        guard !key.isEmpty else { return [] }
        guard let second = index[key.secondaryValue] else { return index[key.primaryValue] ?? [] }
        guard let first = index[key.primaryValue] else { return second }
        return first + second
    }

    // MARK: - Reading the data file

    /// One entry per line: the spelling, then the forms the model produces
    /// instead, then the words that show the name is meant, each column
    /// separated by a tab. Blank lines and lines starting with "#" are ignored,
    /// so the list can carry its own notes.
    static func entries(in text: String) throws -> [LexiconEntry] {
        var entries: [LexiconEntry] = []
        for (number, line) in text.split(whereSeparator: \.isNewline).enumerated() {
            let row = String(line)
            guard !row.hasPrefix("#"), !row.allSatisfy(\.isWhitespace) else { continue }
            let columns = row.split(separator: "\t", omittingEmptySubsequences: false)
            let spelling = columns.first.map { $0.trimmed } ?? ""
            // A line that loses its spelling would otherwise quietly take a name
            // out of the app, so it stops the load instead.
            guard !spelling.isEmpty else { throw LexiconError.lineWithoutSpelling(number + 1) }
            entries.append(
                LexiconEntry(
                    spelling: spelling,
                    heardAs: Lexicon.list(in: columns, at: 1),
                    contextWords: Set(Lexicon.list(in: columns, at: 2))))
        }
        return entries
    }

    private static func list(in columns: [Substring], at index: Int) -> [String] {
        guard columns.count > index else { return [] }
        return columns[index].split(separator: ",")
            .map { $0.trimmed }
            .filter { !$0.isEmpty }
    }
}

extension StringProtocol {
    /// Without the spaces and line breaks around it.
    var trimmed: String {
        guard let first = firstIndex(where: { !$0.isWhitespace }),
            let last = lastIndex(where: { !$0.isWhitespace })
        else { return "" }
        return String(self[first...last])
    }

    /// The number of words in it, counting runs of anything but letters,
    /// digits and inner apostrophes as the gaps between them.
    var words: Int {
        split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }).count
    }
}

extension StringProtocol {
    /// The fewest single-letter changes, additions and removals that turn one
    /// spelling into another.
    func editDistance(to other: some StringProtocol) -> Int {
        let from = Array(uppercased())
        let to = Array(other.uppercased())
        guard !from.isEmpty else { return to.count }
        guard !to.isEmpty else { return from.count }
        var previous = Array(0...to.count)
        var current = [Int](repeating: 0, count: to.count + 1)
        for (row, letter) in from.enumerated() {
            current[0] = row + 1
            for column in 1...to.count {
                let changed = previous[column - 1] + (letter == to[column - 1] ? 0 : 1)
                current[column] = Swift.min(previous[column] + 1, current[column - 1] + 1, changed)
            }
            swap(&previous, &current)
        }
        return previous[to.count]
    }
}
