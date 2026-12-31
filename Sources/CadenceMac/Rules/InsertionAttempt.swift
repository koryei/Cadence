import CadenceCore
import Synchronization

/// Keeps one insertion honest about time.
///
/// Another app can hang at any moment, so the caller stops waiting after a
/// while and reports that the text is in history. From then on the text must not
/// appear at the cursor any more. This type makes the two exclude each other.
final class InsertionAttempt: Sendable {
    private struct State {
        /// The text may be on its way into the other app.
        var isCommitted = false
        var isOverdue = false
    }
    private let state = Mutex(State())
    private let permit: TypingPermit

    init(permit: TypingPermit = TypingPermit()) { self.permit = permit }

    /// Call directly before sending text. If it returns false, do not send.
    func commit() -> Bool {
        permit.ifValid {
            state.withLock { state in
                guard !state.isOverdue else { return false }
                state.isCommitted = true
                return true
            }
        }
    }

    /// False only if the text certainly never left, so that it may be sent again.
    var mayHaveSent: Bool { state.withLock { $0.isCommitted } }

    /// Call when the app certainly ignored the text, before trying another way.
    /// If it returns false, time ran out in the meantime: report that at once,
    /// because nobody else will.
    func withdraw() -> Bool {
        state.withLock { state in
            state.isCommitted = false
            return !state.isOverdue
        }
    }

    /// Call when time is up. Returns true if the text was not sent and now never
    /// will be. If false, the attempt is almost done and will report itself.
    func giveUp() -> Bool {
        state.withLock { state in
            state.isOverdue = true
            return !state.isCommitted
        }
    }
}
