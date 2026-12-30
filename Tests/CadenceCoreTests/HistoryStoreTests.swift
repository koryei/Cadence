import Foundation
import Testing

@testable import CadenceCore

struct HistoryStoreTests {
    let folder: TemporaryFolder
    let clock = ManualClock()

    init() throws { folder = try TemporaryFolder() }

    private func open() throws -> HistoryStore {
        try HistoryStore(directory: folder.url, clock: clock)
    }

    private func entry(_ text: String?, _ outcome: HistoryEntry.Outcome = .saved) -> HistoryEntry {
        var entry = HistoryEntry(id: UUID(), date: clock.date, duration: 1, outcome: outcome)
        entry.text = text
        return entry
    }

    private func addRecording(_ store: HistoryStore, _ id: UUID) throws {
        try RecordingFile(creating: store.newRecordingURL(id)).append(speech(1))
    }

    @Test func damagedEntryDoesNotHideTheOthersAndItsAudioIsRecovered() async throws {
        let store = try open()
        let (good, damaged) = (entry("good"), entry("damaged"))
        try await store.save(good)
        try await store.save(damaged)
        try addRecording(store, damaged.id)
        try Data("{\"id\":".utf8).write(
            to: folder.url.appendingPathComponent("\(damaged.id.uuidString).json"))

        let reopened = try open()
        #expect(await reopened.entry(good.id) == good)
        let recovered = try #require(await reopened.entry(damaged.id))
        #expect(recovered.outcome == .notTranscribed)
        #expect(recovered.duration == 1)
        // The damaged file is set aside, not destroyed.
        #expect(await reopened.unreadableFiles().count == 1)
    }

    @Test func searchFindsTextIgnoringCapitalsAndAccents() async throws {
        let store = try open()
        try await store.save(entry("Meet at the Café"))
        try await store.save(entry("Something else"))
        #expect(await store.search("cafe").map(\.text) == ["Meet at the Café"])
        #expect(await store.search(" ").count == 2)
    }

    @Test func deletedEntryStaysDeleted() async throws {
        let store = try open()
        let entry = entry(nil, .cancelled)
        try await store.save(entry)
        try addRecording(store, entry.id)
        try await store.delete(entry.id)
        // For example, an insertion that finishes after the user deleted it.
        try await store.update(entry)
        #expect(try await open().entries().isEmpty)
        #expect(folder.files("wav").isEmpty)
    }

    @Test func oldTextExpiresButUntranscribedSpeechDoesNot() async throws {
        let store = try open()
        try await store.save(entry("old text"))
        let words = entry(nil, .notTranscribed)
        try await store.save(words)
        try addRecording(store, words.id)
        clock.advance(by: .seconds(31 * 24 * 60 * 60))
        try await store.save(entry("new text"))

        await store.removeExpiredDaily()
        #expect(await store.entries().map(\.text) == ["new text", nil])
        #expect(await store.recording(words.id) != nil)
    }

    @Test func recordingIsKeptUntilACompleteTranscriptIsStored() async throws {
        let store = try open()
        var entry = entry(nil, .notTranscribed)
        try addRecording(store, entry.id)
        await store.deleteRecordingIfTranscribed(entry.id)  // nothing stored
        #expect(await store.recording(entry.id) != nil)
        entry.text = "cut off in the mid"
        entry.mayBeIncomplete = true
        try await store.save(entry)
        await store.deleteRecordingIfTranscribed(entry.id)
        #expect(await store.recording(entry.id) != nil)
        entry.mayBeIncomplete = false
        try await store.save(entry)
        await store.deleteRecordingIfTranscribed(entry.id)
        #expect(await store.recording(entry.id) == nil)
    }

    @Test func onlyTheUserCanReadTheFiles() async throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: folder.url.path)
        let store = try open()
        let entry = entry("private")
        try await store.save(entry)
        try addRecording(store, entry.id)
        #expect(try permissions(folder.url) == 0o700)
        for file in folder.files("json") + folder.files("wav") {
            #expect(try permissions(file) == 0o600)
        }
    }
}
