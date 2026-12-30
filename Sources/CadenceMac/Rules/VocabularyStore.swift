import CadenceCleanup
import CadenceCore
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
        var damagedCopies: [URL] = []
        /// Files that exist but could not be opened. Never written to.
        var unavailable: Set<URL> = []
        /// Corrections that must be made twice, seen once since launch.
        var seenOnce: Set<Correction> = []
    }

    private let state: Mutex<State>
    private let dictionaryFile: EntryFile<DictionaryEntry>
    private let snippetFile: EntryFile<Snippet>

    public init(directory: URL) {
        dictionaryFile = EntryFile(url: directory.appendingPathComponent("dictionary.json"))
        snippetFile = EntryFile(url: directory.appendingPathComponent("snippets.json"))

        var state = State()
        let entries = Self.load(dictionaryFile, into: &state) { _ = try PersonalDictionary($0) }
        let snippets = Self.load(snippetFile, into: &state) { _ = try SnippetCollection($0) }
        // Both lists were just checked, so these cannot fail.
        state.dictionary = (try? PersonalDictionary(entries)) ?? .empty
        state.snippets = (try? SnippetCollection(snippets)) ?? .empty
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
        state.withLock { $0.dictionary = dictionary }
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
        state.withLock { $0.snippets = collection }
    }

    /// Tidies a transcript with the current dictionary and snippets.
    ///
    /// **The formatting seam.** Every dictation reaches the page through this
    /// method, so this is the one place the formatting engine in
    /// `Sources/CadenceFormatting` has to be called from. It is deliberately not
    /// called yet: the engine is reviewed on its own first, and until then this
    /// method does exactly what it did before.
    ///
    /// What the change will be:
    ///
    /// ```swift
    /// TranscriptFormatter.format(
    ///     TranscriptCleaner.clean(transcript, dictionary: dictionary, snippets: snippets))
    /// ```
    ///
    /// Cleanup runs first so that formatting sees the words without the
    /// hesitations in them, and reads a chosen spelling or a snippet's text as
    /// the words it is. Formatting runs last so that its figures, its marks and
    /// its capitals are the ones that reach the page. The target will also need
    /// `CadenceFormatting` in its dependencies in `Package.swift`.
    ///
    /// Two things to watch when this is wired:
    ///
    /// - A snippet whose text contains number words written out, such as
    ///   "twenty five percent", will have them written as figures like any
    ///   other text. A snippet that is already written the way it should appear
    ///   is never changed.
    /// - `TranscriptCleaner` also sets capitals and a final full stop. Both
    ///   rules are idempotent, so running the two in this order is safe; the
    ///   formatting rule only covers text cleanup left alone.
    public func clean(_ transcript: String) -> String {
        let (dictionary, snippets) = state.withLock { ($0.dictionary, $0.snippets) }
        return TranscriptCleaner.clean(transcript, dictionary: dictionary, snippets: snippets)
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
