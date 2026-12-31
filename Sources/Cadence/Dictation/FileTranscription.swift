import CadenceCore
import CadenceMac
import Foundation

/// Takes an audio file dropped on the menu bar icon and puts its text on the
/// clipboard. Nothing here runs until a file is dropped.
@MainActor
final class FileTranscription {
    /// Asked first. If it returns false, it has already shown what is missing.
    var isReady: () -> Bool = { true }

    private let session: DictationSession
    private let history: HistoryStore
    private let inserter: CursorInserter
    private let pill: Pill
    private let isDictating: () -> Bool
    private var work: Task<Void, Never>?

    /// The name of the file being transcribed.
    private(set) var current: String?

    init(
        session: DictationSession, history: HistoryStore, inserter: CursorInserter, pill: Pill,
        isDictating: @escaping () -> Bool
    ) {
        self.session = session
        self.history = history
        self.inserter = inserter
        self.pill = pill
        self.isDictating = isDictating
    }

    func transcribe(_ files: [URL]) {
        guard isReady() else { return }
        guard current == nil else {
            return show(.file(.neutral, "Still transcribing", "Drop the next file afterwards"))
        }
        guard files.count == 1, let file = files.first else {
            return show(.file(.neutral, "One file at a time"))
        }
        let name = Self.short(file.lastPathComponent)
        current = name
        show(.file(.neutral, "Transcribing", name))
        work = Task {
            let message = await message(for: file, name: name)
            // Not over a dictation: its pill matters more, and if it is pasting,
            // the clipboard is on loan to it.
            await session.waitForDictation()
            await inserter.returnClipboard()
            if let text = message.text { Clipboard.copy(text) }
            current = nil
            pill.show(message.banner)
        }
    }

    func cancel() {
        work?.cancel()
        Task { await session.cancelFile() }
    }

    private func message(for file: URL, name: String) async -> (text: String?, banner: PillMessage) {
        let wav = history.newImportURL()
        defer { try? FileManager.default.removeItem(at: wav) }
        do {
            // Off the main thread: a long recording takes a while to convert.
            let conversion = Task.detached { try AudioFileImport.convert(file, to: wav) }
            let isComplete = try await withTaskCancellationHandler {
                try await conversion.value
            } onCancel: {
                conversion.cancel()
            }
            try Task.checkCancellation()
            guard let entry = try await session.transcribeFile(wav), let text = entry.text else {
                return (nil, .file(.neutral, "No words found", name))
            }
            guard isComplete, !entry.mayBeIncomplete else {
                return (text, .file(.problem, "Copied, but may be incomplete", name))
            }
            return (text, .file(.success, "Copied to clipboard", name))
        } catch is CancellationError {
            return (nil, .file(.neutral, "Cancelled", name))
        } catch AudioFileImport.Failure.tooLong {
            return (
                nil,
                .file(.problem, "File too long", "\(AudioFileImport.longestHours) hours at most"))
        } catch AudioFileImport.Failure.unreadable {
            return (nil, .file(.problem, "Couldn't read that file", name))
        } catch is EngineError {
            return (nil, .file(.problem, "Couldn't transcribe", name))
        } catch {
            return (nil, .file(.problem, "Couldn't transcribe", "Check the free space"))
        }
    }

    /// While a dictation is on the pill, it is left alone.
    private func show(_ message: PillMessage) {
        if !isDictating() { pill.show(message) }
    }

    /// The pill is small.
    private static func short(_ name: String) -> String {
        name.count > 28 ? String(name.prefix(27)) + "…" : name
    }
}
