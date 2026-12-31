import CadenceFormatting
import Synchronization

/// Turns the transcripts of one dictation into text for the app it started in.
///
/// Live Stream Mode asks once per phrase, so what was on the screen at the key press
/// is kept until the dictation is over. It must not be read again later: with another
/// app in front by then, a line break might be written that a terminal would run.
public final class DictationText: Sendable {
    private let vocabulary: VocabularyStore
    private let settings: Settings
    private let screen: TermCollector
    private let fit: @Sendable (ScreenContext) -> Void
    private let context = Mutex<ScreenContext?>(nil)

    /// - Parameter fit: called when the text about to be typed may be fitted to
    ///   what stands before the cursor.
    public init(
        vocabulary: VocabularyStore, settings: Settings, screen: TermCollector,
        fit: @escaping @Sendable (ScreenContext) -> Void = { _ in }
    ) {
        self.vocabulary = vocabulary
        self.settings = settings
        self.screen = screen
        self.fit = fit
    }

    /// - Parameter before: what this session wrote so far, or nil for a dictation
    ///   that is inserted in one piece.
    public func tidy(_ transcript: String, after before: String?) -> String {
        let context = context.withLock { known in
            let context = known ?? screen.finish()
            known = context
            return context
        }
        var style = settings.style(for: context.app)
        // "Casual" drops the full stop of one short message. Dropped after every
        // phrase, it would run the sentences into each other.
        if before != nil, style == .casual { style = .plain }
        let text = vocabulary.clean(
            transcript, using: context.terms, style: style,
            startsLowercase: settings.startsCasualLowercase)
        // Only the start of a session meets the text that was there before. Code
        // goes in as heard, and saved text exactly as it was saved.
        if before?.isEmpty ?? true, !style.isCode, !vocabulary.beginsWithSavedText(text) {
            fit(context)
        }
        guard let before else { return text }
        return TranscriptFormatter.phrase(text, from: transcript, after: before, style: style)
    }
}
