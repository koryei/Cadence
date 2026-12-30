import CadenceCleanup
import CadenceMac
import SwiftUI

struct DictionarySettings: View {
    /// An entry being typed. Without an index it is a new one.
    private struct Draft: Identifiable {
        let id = UUID()
        var index: Int?
        var written = ""
        var heardAs = ""
    }

    let store: VocabularyStore
    @State private var entries: [DictionaryEntry]
    @State private var draft: Draft?
    @State private var problem: String?

    init(store: VocabularyStore) {
        self.store = store
        _entries = State(initialValue: store.dictionary.entries)
    }

    var body: some View {
        VStack(alignment: .leading) {
            EntryList(
                entries: entries, emptyTitle: "No words yet",
                emptyText: "Add names and terms that Cadence should spell your way.",
                symbol: "character.book.closed",
                add: { draft = Draft() },
                edit: { index in
                    let entry = entries[index]
                    draft = Draft(
                        index: index, written: entry.written,
                        heardAs: entry.heardAs.joined(separator: ", "))
                },
                remove: { index in
                    var changed = entries
                    changed.remove(at: index)
                    do { try replace(with: changed) } catch { problem = explain(error) }
                }
            ) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.written)
                    if !entry.heardAs.isEmpty {
                        Text("Heard as \(entry.heardAs.joined(separator: ", "))")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            if let problem { ProblemText(problem).padding([.horizontal, .bottom]) }
        }
        .sheet(item: $draft) {
            DictionarySheet(index: $0.index, written: $0.written, heardAs: $0.heardAs, save: save)
        }
    }

    private func save(_ entry: DictionaryEntry, at index: Int?) throws {
        var changed = entries
        if let index { changed[index] = entry } else { changed.append(entry) }
        try replace(with: changed)
    }

    private func replace(with changed: [DictionaryEntry]) throws {
        try store.setDictionary(changed)
        entries = changed
        problem = nil
    }
}

private struct DictionarySheet: View {
    let index: Int?
    @State var written: String
    @State var heardAs: String
    let save: (DictionaryEntry, Int?) throws -> Void

    var body: some View {
        EntrySheet(title: index == nil ? "Add a word" : "Edit word") {
            let forms = heardAs.split(whereSeparator: { $0 == "," || $0.isNewline })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            try save(DictionaryEntry(written: written, heardAs: forms), index)
        } fields: {
            EntryField(name: "Spelling", help: "Exactly as it should appear.") {
                TextField("", text: $written, prompt: Text("Siobhan"))
            }
            EntryField(
                name: "Also heard as (optional)",
                help: "What Cadence writes by mistake. Separate with commas."
            ) {
                TextField("", text: $heardAs, prompt: Text("shiv on, chevonne"))
            }
        }
    }
}
