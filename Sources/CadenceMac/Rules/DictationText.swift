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
    private let context = Mutex<ScreenContext?>(nil)

    public init(vocabulary: VocabularyStore, settings: Settings, screen: TermCollector) {
        self.vocabulary = vocabulary
        self.settings = settings
        self.screen = screen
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
        guard let before else { return text }
        return TranscriptFormatter.phrase(text, from: transcript, after: before, style: style)
    }
}
