import CadenceCleanup
import CadenceCore
import CadenceFormatting
import CadenceRespell
import Foundation
import Synchronization

/// The user's dictionary and snippets: saved on disk, and ready for use in the
/// next dictation as soon as they change.
public final class VocabularyStore: Sendable {
    public enum StorageError: Error, CustomStringConvertible {
        case fileUnavailable(URL)

        public var description: String {
            switch self {
            case .fileUnavailable(let url):
                "Cadence cannot open \(url.lastPathComponent), so it will not replace it."
            }
        }
    }

    private struct State {
        var dictionary = PersonalDictionary.empty
        var snippets = SnippetCollection.empty
        var names: PersonalNames?
        var pipeline = TextPipeline()
        var damagedCopies: [URL] = []
        /// Files that exist but could not be opened. Never written to.
        var unavailable: Set<URL> = []
        /// Corrections that must be made twice, seen once since launch.
        var seenOnce: Set<Correction> = []

        /// Call after every change to the dictionary or the snippets.
        mutating func preparePipeline(_ matcher: (any TermMatcher)?) {
            pipeline = TextPipeline(dictionary: dictionary, snippets: snippets, matcher: matcher, names: names)
        }
    }

    private let state: Mutex<State>
    private let dictionaryFile: EntryFile<DictionaryEntry>
    private let snippetFile: EntryFile<Snippet>

    private let matcher: (any TermMatcher)?

    /// - Parameter matcher: respells misheard names. Without it they stay as heard.
    public init(directory: URL, matcher: (any TermMatcher)? = nil) {
        self.matcher = matcher
        dictionaryFile = EntryFile(url: directory.appendingPathComponent("dictionary.json"))
        snippetFile = EntryFile(url: directory.appendingPathComponent("snippets.json"))

        var state = State()
        let entries = Self.load(dictionaryFile, into: &state) { _ = try PersonalDictionary($0) }
        let snippets = Self.load(snippetFile, into: &state) { _ = try SnippetCollection($0) }
        // Both lists were just checked, so these cannot fail.
        state.dictionary = (try? PersonalDictionary(entries)) ?? .empty
        state.snippets = (try? SnippetCollection(snippets)) ?? .empty
        state.preparePipeline(matcher)
        self.state = Mutex(state)
    }

    public var dictionary: PersonalDictionary { state.withLock { $0.dictionary } }
    public var snippets: SnippetCollection { state.withLock { $0.snippets } }
    /// Damaged files found at launch, so that the user can be told.
    public var damagedCopies: [URL] { state.withLock { $0.damagedCopies } }

    /// - Throws: `VocabularyError` if entries conflict. Nothing changes then.
    public func setDictionary(_ entries: [DictionaryEntry]) throws {
        let dictionary = try PersonalDictionary(entries)
        try save(entries, to: dictionaryFile)
        state.withLock {
            $0.dictionary = dictionary
            $0.preparePipeline(matcher)
        }
    }

    /// Posted after learning, so that an open settings window can show it.
    public static let didLearn = Notification.Name("CadenceDictionaryDidLearn")

    /// Remembers a correction for the next dictation. Call on the main thread,
    /// like every other change, so that two changes cannot overwrite each other.
    @MainActor
    public func learn(_ correction: Correction) throws {
        if correction.needsRepeat,
            state.withLock({ $0.seenOnce.insert(correction).inserted })
        {
            return
        }
        guard
            let entries = dictionary.learning(
                heard: correction.heard, written: correction.written)
        else { return }
        try setDictionary(entries)
        NotificationCenter.default.post(name: Self.didLearn, object: nil)
    }

    /// - Throws: `VocabularyError` if triggers conflict. Nothing changes then.
    public func setSnippets(_ snippets: [Snippet]) throws {
        let collection = try SnippetCollection(snippets)
        try save(snippets, to: snippetFile)
        state.withLock {
            $0.snippets = collection
            $0.preparePipeline(matcher)
        }
    }

    /// Turns what the engine wrote into the text to insert.
    ///
    /// - Parameters:
    ///   - terms: names that were on the screen at the key press.
    ///   - style: how text should look in the app it goes to.
    ///   - startsLowercase: for the casual style only.
    public func clean(
        _ transcript: String, using terms: [ScreenTerm] = [], style: WritingStyle = .plain,
        startsLowercase: Bool = false
    ) -> String {
        state.withLock { $0.pipeline }
            .tidy(transcript, using: terms, style: style, startsLowercase: startsLowercase)
    }

    /// Whether a text opens with a snippet or a dictionary spelling, whose capital
    /// is the person's own choice.
    public func beginsWithSavedText(_ text: String) -> Bool {
        state.withLock { state in
            state.snippets.snippets.contains { text.hasPrefix($0.expansion) }
                || state.dictionary.entries.contains { text.hasPrefix($0.written) }
        }
    }

    /// The names of the person and the people they know. Only ever kept in memory.
    public func setNames(_ names: PersonalNames) {
        state.withLock {
            $0.names = names
            $0.preparePipeline(matcher)
        }
    }

    private func save<Element>(_ elements: [Element], to file: EntryFile<Element>) throws {
        guard !state.withLock({ $0.unavailable.contains(file.url) }) else {
            throw StorageError.fileUnavailable(file.url)
        }
        try file.save(elements)
    }

    private static func load<Element>(
        _ file: EntryFile<Element>, into state: inout State, check: ([Element]) throws -> Void
    ) -> [Element] {
        guard let loaded = try? file.load(check: check) else {
            state.unavailable.insert(file.url)
            return []
        }
        if let copy = loaded.damagedCopy { state.damagedCopies.append(copy) }
        return loaded.elements
    }
}
