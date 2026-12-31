import CadenceFormatting
import Foundation
import Synchronization
import Testing

@testable import CadenceMac

struct DictationTextTests {
    private func text(in app: String, _ change: (inout Settings) -> Void = { _ in }) -> DictationText {
        var settings = Settings()
        change(&settings)
        let screen = TermCollector()
        screen.note(FrontApp(bundleID: app))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("no such folder")
        return DictationText(
            vocabulary: VocabularyStore(directory: folder), settings: settings, screen: screen)
    }

    /// Later phrases are joined to what was typed, never fitted to the old screen.
    @Test func onlyTheStartOfASessionIsFittedToTheCursor() {
        let offers = Mutex(0)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("no such folder")
        let notes = DictationText(
            vocabulary: VocabularyStore(directory: folder), settings: Settings(),
            screen: TermCollector(), fit: { _ in offers.withLock { $0 += 1 } })

        _ = notes.tidy("The plan.", after: nil)
        _ = notes.tidy("The plan.", after: "")
        _ = notes.tidy("It works.", after: "The plan")
        #expect(offers.withLock { $0 } == 2)
    }

    /// The screen is read once. If the second phrase had forgotten the terminal, its
    /// line break would run the command.
    @Test func everyPhraseKnowsItIsForATerminal() {
        let terminal = text(in: "com.apple.Terminal")
        var typed = ""
        for phrase in ["git status", "and then, new line, git push", "New line."] {
            typed += terminal.tidy(phrase, after: typed)
        }
        #expect(typed.hasPrefix("git status "))
        let hasLineBreak = typed.contains(where: \.isNewline)
        #expect(!hasLineBreak)
    }

    @Test func casualPhrasesKeepTheirFullStops() {
        let chat = text(in: "com.tinyspeck.slackmacgap") { $0.isCasualInChat = true }
        #expect(chat.tidy("See you at five.", after: nil) == "See you at five")
        #expect(chat.tidy("See you at five.", after: "") == "See you at five.")
    }
}
