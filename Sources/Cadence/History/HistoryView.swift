import CadenceCore
import SwiftUI

struct HistoryView: View {
    @State var model: HistoryModel
    @State private var phrase = ""
    @State private var deleting: HistoryModel.Item?

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search", text: $phrase, prompt: Text("Search"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .padding(12)
            if let problem = model.problem {
                ProblemText(problem).padding([.horizontal, .bottom], 12)
            }
            Divider()
            list
            Divider()
            Text(footnote)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .task(id: phrase) {
            // Wait for a pause in typing before searching.
            if !phrase.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled else { return }
            await model.search(phrase)
        }
        .confirmationDialog(
            "Delete this dictation?", isPresented: isDeleting, presenting: deleting
        ) { item in
            Button("Delete", role: .destructive) { Task { await model.delete(item) } }
        } message: { _ in
            Text("This can't be undone.")
        }
    }

    private var list: some View {
        List(model.items) { item in
            HistoryRow(
                item: item, isTranscribing: model.transcribing == item.id,
                canTranscribe: model.transcribing == nil,
                transcribe: { Task { await model.transcribe(item) } },
                delete: { deleting = item })
        }
        .listStyle(.inset)
        .overlay {
            if model.isLoaded, model.items.isEmpty {
                if phrase.isEmpty {
                    ContentUnavailableView(
                        "No dictations yet", systemImage: "waveform",
                        description: Text("What you dictate is kept here, on this Mac."))
                } else {
                    ContentUnavailableView.search(text: phrase)
                }
            }
        }
    }

    private var footnote: String {
        let rule = "Dictations are deleted after 30 days. Recordings that weren't transcribed stay until you delete them."
        guard model.unreadableCount > 0 else { return rule }
        return "\(model.unreadableCount) damaged files couldn't be read. " + rule
    }

    private var isDeleting: Binding<Bool> {
        Binding { deleting != nil } set: { if !$0 { deleting = nil } }
    }
}

private struct HistoryRow: View {
    let item: HistoryModel.Item
    let isTranscribing: Bool
    let canTranscribe: Bool
    let transcribe: () -> Void
    let delete: () -> Void

    private var entry: HistoryEntry { item.entry }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let text = entry.text {
                    Text(text).lineLimit(4).textSelection(.enabled)
                } else {
                    Text(entry.outcome.missingText).foregroundStyle(.secondary)
                }
                Text(caption).font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            buttons
        }
        .padding(.vertical, 6)
        .contextMenu {
            if let text = entry.text { Button("Copy") { Clipboard.copy(text) } }
            if item.hasRecording { Button("Transcribe", action: transcribe).disabled(!canTranscribe) }
            Button("Delete…", action: delete)
        }
    }

    private var buttons: some View {
        HStack(spacing: 4) {
            if isTranscribing {
                ProgressView().controlSize(.small)
            } else if item.hasRecording {
                Button("Transcribe", action: transcribe).disabled(!canTranscribe)
            }
            if let text = entry.text {
                iconButton("Copy", "doc.on.doc") { Clipboard.copy(text) }
            }
            iconButton("Delete", "trash", action: delete)
        }
    }

    private func iconButton(
        _ name: String, _ symbol: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(name, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .help(name)
    }

    private var caption: String {
        let date = entry.date.formatted(.dateTime.day().month().hour().minute())
        var parts = [date, "\(max(1, Int(entry.duration.rounded()))) s"]
        if let note = entry.outcome.note, entry.text != nil { parts.append(note) }
        if entry.mayBeIncomplete { parts.append("The end may be missing") }
        return parts.joined(separator: " · ")
    }
}

extension HistoryEntry.Outcome {
    /// Shown in place of the text when there is none.
    fileprivate var missingText: String {
        switch self {
        case .cancelled: "Cancelled"
        case .noWords: "No words found"
        case .tooShort: "Too short to transcribe"
        case .notTranscribed, .saved, .inserted: "Not transcribed yet"
        }
    }

    fileprivate var note: String? {
        switch self {
        case .saved: "Not inserted"
        case .cancelled: "Cancelled"
        case .inserted, .noWords, .tooShort, .notTranscribed: nil
        }
    }
}
