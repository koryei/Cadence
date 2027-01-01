import CadenceCore

/// How a dictation ended, in a few words. If the words did not reach the cursor,
/// the message says where they are.
struct PillMessage: Equatable {
    enum Tone { case success, neutral, problem }

    var tone: Tone
    var title: String
    var detail: String?

    /// Nil if nothing should be shown.
    init?(_ state: DictationState, cancellation: HotkeyGesture.Cancellation?) {
        switch (state, cancellation) {
        case (.preparing, _), (.listening, _), (.processing, _):
            return nil
        // Shown whatever else happened: words arrived, or may be missing.
        case (.inserted, _):
            self.init(.success, "Inserted")
        case (.failed(.storageUnavailable), _):
            self.init(.problem, "Couldn't save", "Check that this Mac has free space")

        case (_, .typing):
            return nil
        case (_, .singleTap):
            self.init(.neutral, "Hold to talk", "Or tap twice to type as you speak")
        case (.failed(.noSpeech), .byUser), (.failed(.microphoneNotReady), .byUser):
            self.init(.neutral, "Cancelled")

        case (.savedToHistoryOnly(let reason), _):
            switch reason {
            case .cancelled: self.init(.neutral, "Cancelled", "Kept in History")
            case .tooShort: self.init(.neutral, "Too short", "Kept in History")
            case .noWords: self.init(.neutral, "No words found", "Recording kept in History")
            case .insertionFailed(.noTextField):
                self.init(.neutral, "Saved to History", "No text field was selected")
            case .insertionFailed(.rejectedByApp):
                self.init(.neutral, "Saved to History", "This app didn't take the text")
            case .insertionFailed(.otherAppInFront):
                self.init(.neutral, "Saved to History", "You had switched to another app")
            case .insertionFailed(.permissionMissing):
                self.init(.problem, "Saved to History", "Accessibility access is off")
            }
        case (.failed(.notTranscribed), _):
            self.init(.problem, "Couldn't transcribe", "Recording kept in History")
        case (.failed(.noSpeech), _):
            self.init(.neutral, "Didn't hear anything")
        case (.failed(.microphoneUnavailable), _):
            self.init(.problem, "Microphone not available")
        case (.failed(.microphoneNotReady), _):
            self.init(.problem, "Microphone wasn't ready", "Speak once “Getting ready” is gone")
        }
    }

    /// About a dropped file rather than a dictation.
    static func file(_ tone: Tone, _ title: String, _ detail: String? = nil) -> PillMessage {
        PillMessage(tone, title, detail)
    }

    private init(_ tone: Tone, _ title: String, _ detail: String? = nil) {
        self.tone = tone
        self.title = title
        self.detail = detail
    }

    /// Long enough to read, short enough not to linger.
    var duration: Duration { detail == nil ? .milliseconds(1_000) : .milliseconds(3_500) }

    var spoken: String { [title, detail].compactMap(\.self).joined(separator: ". ") }
}
