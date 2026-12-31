import CadenceFormatting
import Foundation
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
