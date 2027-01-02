import CadenceCore
import Testing

@testable import Cadence

struct PillMessageTests {
    /// Whenever words did not reach the cursor, the user is told where they are.
    @Test func keptWordsAreAlwaysPointedOut() {
        let kept: [DictationState] = [
            .savedToHistoryOnly(.cancelled), .savedToHistoryOnly(.tooShort),
            .savedToHistoryOnly(.noWords), .savedToHistoryOnly(.insertionFailed(.noTextField)),
            .savedToHistoryOnly(.insertionFailed(.permissionMissing)),
            .savedToHistoryOnly(.insertionFailed(.rejectedByApp)),
            .savedToHistoryOnly(.insertionFailed(.otherAppInFront)), .failed(.notTranscribed),
        ]
        for state in kept {
            for cancellation in [nil, HotkeyGesture.Cancellation.byUser] {
                let message = PillMessage(state, cancellation: cancellation)
                #expect(message?.spoken.contains("History") == true, "\(state)")
            }
        }
    }

    @Test func typingShowsNothingUnlessWordsAreAtRisk() {
        #expect(PillMessage(.savedToHistoryOnly(.cancelled), cancellation: .typing) == nil)
        #expect(PillMessage(.failed(.noSpeech), cancellation: .typing) == nil)
        #expect(PillMessage(.failed(.storageUnavailable), cancellation: .typing) != nil)
    }

    /// Without this, someone who spoke too early sees nothing typed and no reason.
    @Test func speakingTooEarlyIsExplained() {
        let state = DictationState.failed(.microphoneNotReady)
        #expect(PillMessage(state, cancellation: nil)?.detail?.contains("Getting ready") == true)
        #expect(PillMessage(state, cancellation: .byUser)?.title == "Cancelled")
        #expect(PillMessage(state, cancellation: .typing) == nil)
    }

    /// Esc can arrive just after the text did.
    @Test func aLateCancelDoesNotHideThatTextWasInserted() {
        #expect(PillMessage(.inserted, cancellation: .byUser)?.title == "Inserted")
    }
}
