import CadenceCore
import CadenceCleanup
import Foundation
import Testing

@testable import CadenceMac

/// A folder that disappears with the test.
final class ScratchFolder: Sendable {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cadence test \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    func file(_ name: String) -> URL { url.appendingPathComponent(name) }
    func write(_ text: String, to name: String) throws { try Data(text.utf8).write(to: file(name)) }
    func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
}

struct StorageTests {
    @Test func entriesSurviveARestartAndStayPrivate() throws {
        let folder = try ScratchFolder()
        try VocabularyStore(directory: folder.url)
            .setDictionary([DictionaryEntry(written: "Koryei", heardAs: ["corey eye"])])

        let reopened = VocabularyStore(directory: folder.url)
        #expect(reopened.clean("Ask corey eye about it.") == "Ask Koryei about it.")
        let attributes = try FileManager.default.attributesOfItem(
            atPath: folder.file("dictionary.json").path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func oneBadEntryDoesNotTakeTheOthersWithIt() throws {
        let folder = try ScratchFolder()
        let original = """
            [{"written": "Koryei"}, {"written": ""}, {"oops": 1}, {"written": "Fjord"},
             {"written": "koryei"}]
            """
        try folder.write(original, to: "dictionary.json")

        let store = VocabularyStore(directory: folder.url)
        #expect(store.dictionary.entries.map(\.written) == ["Koryei", "Fjord"])
        let copy = try #require(store.damagedCopies.first)
        #expect(try folder.text(copy) == original)
        // The repaired file is fine, so the next launch has nothing to report.
        let reopened = VocabularyStore(directory: folder.url)
        #expect(reopened.dictionary.entries.count == 2)
        #expect(reopened.damagedCopies.isEmpty)
    }

    @Test func earlierDamagedCopiesAreNotReplaced() throws {
        let folder = try ScratchFolder()
        var copies: Set<URL> = []
        for damage in ["{{{", "[1, 2"] {
            try folder.write(damage, to: "snippets.json")
            let store = VocabularyStore(directory: folder.url)
            #expect(store.snippets == .empty)
            let copy = try #require(store.damagedCopies.first)
            #expect(try folder.text(copy) == damage)
            copies.insert(copy)
        }
        #expect(copies.count == 2)
    }

    /// Here the file cannot be read at all, so nobody knows what is in it.
    @Test func aFileThatCannotBeOpenedIsNeverReplaced() throws {
        let folder = try ScratchFolder()
        try FileManager.default.createDirectory(
            at: folder.file("snippets.json"), withIntermediateDirectories: true)
        let store = VocabularyStore(directory: folder.url)
        #expect(throws: VocabularyStore.StorageError.self) {
            try store.setSnippets([Snippet(trigger: "my address", expansion: "1 Main Street")])
        }
    }

    @Test func refusedEntriesChangeNothing() throws {
        let folder = try ScratchFolder()
        let store = VocabularyStore(directory: folder.url)
        let entry = try DictionaryEntry(written: "Koryei")
        try store.setDictionary([entry])
        #expect(throws: VocabularyError.self) { try store.setDictionary([entry, entry]) }
        #expect(store.dictionary.entries == [entry])
        #expect(VocabularyStore(directory: folder.url).dictionary.entries == [entry])
    }

    @Test func oneBadSettingDoesNotResetTheOthers() throws {
        let folder = try ScratchFolder()
        try folder.write(
            #"{"hotkey": "a key from the future", "hasFinishedSetup": true}"#, to: "settings.json")
        let store = SettingsStore(directory: folder.url)
        #expect(store.current.hotkey == .rightOption)
        #expect(store.current.hasFinishedSetup)
        // Settings from before a choice existed get its default.
        #expect(store.current.updatesAutomatically)
        try store.update {
            $0.hotkey = .globe
            $0.updatesAutomatically = false
        }
        let reopened = SettingsStore(directory: folder.url).current
        #expect(reopened.hotkey == .globe)
        #expect(!reopened.updatesAutomatically)
    }

    @Test(arguments: [
        (#"{"everyMilliseconds": 100, "count": 5}"#, Warming(everyMilliseconds: 100, count: 5)),
        (#"{"everyMilliseconds": 1, "count": 5}"#, nil),
        (#"{"everyMilliseconds": 100, "count": 500}"#, nil),
    ])
    func warmingIsOffUnlessTheFileAsksForItSensibly(saved: String, expected: Warming?) throws {
        let folder = try ScratchFolder()
        #expect(SettingsStore(directory: folder.url).current.gpuWarming == nil)
        try folder.write(#"{"gpuWarming": \#(saved)}"#, to: "settings.json")
        #expect(SettingsStore(directory: folder.url).current.gpuWarming == expected)
    }
}
