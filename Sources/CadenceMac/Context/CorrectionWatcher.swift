import AppKit
import Carbon.HIToolbox
import Synchronization

/// Notices when someone corrects a word that Cadence just inserted.
///
/// It looks at the same place in the same text field for a few seconds, then
/// stops. The text is compared in memory and dropped; only the corrected word is
/// passed on. It looks again and again instead of waiting for news, because many
/// apps never announce that their text changed.
public final class CorrectionWatcher: Sendable {
    private static let pause = Duration.milliseconds(500)
    /// A pasted text needs a moment to arrive.
    private static let looksUntilArrival = 3
    /// 4 seconds. An edit that is under way by then gets up to 2 more to finish,
    /// so that a word which is only half typed is never learned.
    private static let usualLooks = 8
    private static let mostLooks = 12

    private let isKnownName: @Sendable (String) -> Bool
    private let learn: @MainActor @Sendable (Correction) -> Void
    private let current = Mutex<Task<Void, Never>?>(nil)

    /// - Parameter isKnownName: whether a spelling is a name Cadence knows.
    public init(
        isKnownName: @escaping @Sendable (String) -> Bool = { _ in false },
        learn: @escaping @MainActor @Sendable (Correction) -> Void
    ) {
        self.isKnownName = isKnownName
        self.learn = learn
    }

    /// Replaces the watch over the previous text.
    func watch(_ inserted: InsertedText) {
        let next = Task.detached(priority: .utility) { [isKnownName, learn] in
            guard let edited = await Self.follow(inserted), edited != inserted.text else { return }
            await MainActor.run {
                let corrections = CorrectionRules.corrections(
                    from: inserted.text, to: edited, isKnownName: isKnownName
                ) { Spelling.kind(of: $0) }
                for correction in corrections { learn(correction) }
            }
        }
        current.withLock { task in
            task?.cancel()
            task = next
        }
    }

    /// More text is about to appear behind the one being watched.
    func stop() { current.withLock { $0?.cancel() } }

    private static func follow(_ inserted: InsertedText) async -> String? {
        var watch = CorrectionWatch(inserted: inserted.text)
        /// The length of everything in the field once our text had arrived.
        var arrivedLength: Int?
        for look in 1...mostLooks {
            try? await Task.sleep(for: pause)
            // While secure input is on, someone is typing a password somewhere.
            guard !Task.isCancelled, !IsSecureEventInputEnabled(),
                let length = inserted.element.content().length
            else { break }

            guard let arrivedLength else {
                if inserted.read(longerBy: 0) == inserted.text {
                    arrivedLength = length
                } else if look >= looksUntilArrival {
                    // Not where we expect it, so we cannot tell what is ours.
                    return nil
                }
                continue
            }
            guard let text = inserted.read(longerBy: length - arrivedLength), watch.see(text) else {
                break
            }
            if look >= usualLooks, watch.isSettled { break }
        }
        return watch.settled
    }
}

/// Text that Cadence put into a field, and where.
///
/// `@unchecked Sendable`: nothing here changes, and Accessibility questions may be
/// asked from any thread.
struct InsertedText: @unchecked Sendable {
    /// Room for a longer spelling, not for whatever is written afterwards.
    private static let mostExtra = 60

    let text: String
    let element: FocusedElement
    let start: Int

    func read(longerBy extra: Int) -> String? {
        let length = max(0, text.utf16.count + min(extra, Self.mostExtra))
        return element.text(in: start..<(start + length))
    }
}

/// The Mac's own English dictionary. It is part of macOS and works offline.
@MainActor
enum Spelling {
    static func kind(of word: String) -> WordKind {
        if isKnown(word.lowercased()) { return .everyday }
        return isKnown(word.capitalized) ? .name : .unknown
    }

    private static func isKnown(_ word: String) -> Bool {
        let mistake = NSSpellChecker.shared.checkSpelling(
            of: word, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0,
            wordCount: nil)
        return mistake.length == 0
    }
}
