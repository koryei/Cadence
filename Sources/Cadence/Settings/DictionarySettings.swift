import CadenceCleanup
import CadenceMac
import SwiftUI

struct DictionarySettings: View {
    /// An entry being typed. Without an original it is a new one.
    private struct Draft: Identifiable {
        let id = UUID()
        var original: DictionaryEntry?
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
                emptyText: "Cadence adds a name here when you correct it. You can also add your own.",
                add: { draft = Draft() },
                edit: { index in
                    let entry = entries[index]
                    draft = Draft(
                        original: entry, written: entry.written,
                        heardAs: entry.heardAs.joined(separator: ", "))
                },
                remove: { index in
                    let removed = entries[index]
                    let changed = store.dictionary.entries.filter { $0 != removed }
                    do { try replace(with: changed) } catch { problem = explain(error) }
                }
            ) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.written)
                    if entry.isLearned {
                        Text("Learned from your correction")
                            .font(Brand.small).foregroundStyle(Brand.quiet)
                    }
                    if !entry.heardAs.isEmpty {
                        Text("Heard as \(entry.heardAs.joined(separator: ", "))")
                            .font(Brand.small).foregroundStyle(Brand.quiet)
                    }
                }
            }
            if let problem { ProblemText(problem).padding([.horizontal, .bottom]) }
        }
        .sheet(item: $draft) {
            DictionarySheet(original: $0.original, written: $0.written, heardAs: $0.heardAs, save: save)
        }
        .onReceive(NotificationCenter.default.publisher(for: VocabularyStore.didLearn)) { _ in
            entries = store.dictionary.entries
        }
    }

    /// Starts from the stored entries, because a word may have been learned while
    /// the sheet was open. An entry the person edits becomes their own.
    private func save(_ entry: DictionaryEntry, replacing original: DictionaryEntry?) throws {
        var changed = store.dictionary.entries
        if let original, let index = changed.firstIndex(of: original) {
            changed[index] = entry
        } else {
            changed.append(entry)
        }
        try replace(with: changed)
    }

    private func replace(with changed: [DictionaryEntry]) throws {
        try store.setDictionary(changed)
        entries = changed
        problem = nil
    }
}

private struct DictionarySheet: View {
    let original: DictionaryEntry?
    @State var written: String
    @State var heardAs: String
    let save: (DictionaryEntry, DictionaryEntry?) throws -> Void

    var body: some View {
        EntrySheet(title: original == nil ? "Add a word" : "Edit word") {
            let forms = heardAs.split(whereSeparator: { $0 == "," || $0.isNewline })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            try save(DictionaryEntry(written: written, heardAs: forms), original)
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
