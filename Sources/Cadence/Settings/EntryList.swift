import SwiftUI

/// A list with buttons to add, edit and remove, shared by the dictionary and the
/// snippets.
struct EntryList<Entry, Row: View>: View {
    let entries: [Entry]
    let emptyTitle: String
    let emptyText: String
    let add: () -> Void
    let edit: (Int) -> Void
    let remove: (Int) -> Void
    @ViewBuilder let row: (Entry) -> Row
    @State private var selection: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            List(selection: $selection) {
                ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                    row(entry).tag(index).padding(.vertical, 2)
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .card()
            .contextMenu(forSelectionType: Int.self) { indexes in
                if let index = indexes.first {
                    Button("Edit…") { edit(index) }
                    Button("Remove") { removeEntry(index) }
                }
            } primaryAction: { indexes in
                if let index = indexes.first { edit(index) }
            }
            .onDeleteCommand { if let selection { removeEntry(selection) } }
            .overlay {
                if entries.isEmpty {
                    EmptyNote(title: emptyTitle, text: emptyText)
                }
            }
            HStack {
                Button("Add…", action: add)
                Button("Edit…") { if let selection { edit(selection) } }.disabled(selection == nil)
                Button("Remove") { if let selection { removeEntry(selection) } }
                    .disabled(selection == nil)
            }
            .buttonStyle(.brand)
        }
        .padding(20)
    }

    private func removeEntry(_ index: Int) {
        selection = nil
        remove(index)
    }
}

/// The sheet for one entry. It stays open until the entry is accepted, so that a
/// refused entry never has to be typed again.
struct EntrySheet<Fields: View>: View {
    let title: String
    let save: () throws -> Void
    @ViewBuilder let fields: Fields
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(Brand.title(20))
            fields
            if let problem { ProblemText(problem) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        try save()
                        dismiss()
                    } catch {
                        problem = explain(error)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.brandPrimary)
            }
            .buttonStyle(.brand)
        }
        .padding(20)
        .frame(width: 380)
        .background(Brand.ink)
        .branded()
    }
}

/// A text field with its name above and an explanation below.
struct EntryField<Field: View>: View {
    let name: String
    let help: String
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(Brand.strong)
            field.modifier(BrandFieldStyle()).accessibilityLabel(name)
            Text(help).font(Brand.small).foregroundStyle(Brand.quiet)
        }
    }
}
