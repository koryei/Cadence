import CadenceCleanup
import CadenceMac
import SwiftUI

struct SnippetSettings: View {
    private struct Draft: Identifiable {
        let id = UUID()
        var index: Int?
        var trigger = ""
        var expansion = ""
    }

    let store: VocabularyStore
    @State private var snippets: [Snippet]
    @State private var draft: Draft?
    @State private var problem: String?

    init(store: VocabularyStore) {
        self.store = store
        _snippets = State(initialValue: store.snippets.snippets)
    }

    var body: some View {
        VStack(alignment: .leading) {
            EntryList(
                entries: snippets, emptyTitle: "No snippets yet",
                emptyText: "Say a short phrase to insert a longer text, such as your address.",
                symbol: "text.badge.plus",
                add: { draft = Draft() },
                edit: { index in
                    draft = Draft(
                        index: index, trigger: snippets[index].trigger,
                        expansion: snippets[index].expansion)
                },
                remove: { index in
                    var changed = snippets
                    changed.remove(at: index)
                    do { try replace(with: changed) } catch { problem = explain(error) }
                }
            ) { snippet in
                VStack(alignment: .leading, spacing: 2) {
                    Text(snippet.trigger)
                    Text(snippet.expansion)
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if let problem { ProblemText(problem).padding([.horizontal, .bottom]) }
        }
        .sheet(item: $draft) {
            SnippetSheet(index: $0.index, trigger: $0.trigger, expansion: $0.expansion, save: save)
        }
    }

    private func save(_ snippet: Snippet, at index: Int?) throws {
        var changed = snippets
        if let index { changed[index] = snippet } else { changed.append(snippet) }
        try replace(with: changed)
    }

    private func replace(with changed: [Snippet]) throws {
        try store.setSnippets(changed)
        snippets = changed
        problem = nil
    }
}

private struct SnippetSheet: View {
    let index: Int?
    @State var trigger: String
    @State var expansion: String
    let save: (Snippet, Int?) throws -> Void

    var body: some View {
        EntrySheet(title: index == nil ? "Add a snippet" : "Edit snippet") {
            try save(Snippet(trigger: trigger, expansion: expansion), index)
        } fields: {
            EntryField(name: "When you say", help: "Say it on its own, not inside a sentence.") {
                TextField("", text: $trigger, prompt: Text("my address"))
            }
            EntryField(name: "Cadence inserts", help: "Inserted exactly as typed here.") {
                TextEditor(text: $expansion)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .frame(height: 90)
                    .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
            }
        }
    }
}
