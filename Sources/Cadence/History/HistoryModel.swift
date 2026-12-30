import CadenceCore
import Foundation
import Observation

@MainActor
@Observable
final class HistoryModel {
    struct Item: Identifiable, Equatable {
        let entry: HistoryEntry
        /// The recording is still there, so it can be transcribed again.
        let hasRecording: Bool
        var id: UUID { entry.id }
    }

    private(set) var items: [Item] = []
    private(set) var isLoaded = false
    private(set) var unreadableCount = 0
    /// One at a time, because each needs its own speech model in memory.
    private(set) var transcribing: UUID?
    var problem: String?

    private let store: HistoryStore
    private let retry: (UUID) async throws -> HistoryEntry
    private var phrase = ""

    init(store: HistoryStore, retry: @escaping (UUID) async throws -> HistoryEntry) {
        self.store = store
        self.retry = retry
    }

    func search(_ phrase: String) async {
        self.phrase = phrase
        await reload()
    }

    func transcribe(_ item: Item) async {
        guard transcribing == nil else { return }
        transcribing = item.id
        defer { transcribing = nil }
        do {
            let entry = try await retry(item.id)
            problem = entry.outcome == .noWords ? "No words were found in that recording." : nil
        } catch {
            problem = "That recording couldn't be transcribed. It is still here to try again."
        }
        await reload()
    }

    func delete(_ item: Item) async {
        do {
            try await store.delete(item.id)
            problem = nil
        } catch {
            problem = "That dictation couldn't be deleted."
        }
        await reload()
    }

    private func reload() async {
        var found: [Item] = []
        for entry in await store.search(phrase) {
            // Complete transcripts have no recording any more, so skip asking.
            let mayHaveRecording = entry.text == nil || entry.mayBeIncomplete
            let hasRecording = mayHaveRecording ? await store.recording(entry.id) != nil : false
            found.append(Item(entry: entry, hasRecording: hasRecording))
        }
        unreadableCount = await store.unreadableFiles().count
        // A newer search may have overtaken this one.
        guard !Task.isCancelled else { return }
        items = found
        isLoaded = true
    }
}
