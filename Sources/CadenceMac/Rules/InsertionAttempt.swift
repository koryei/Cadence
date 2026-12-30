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

    /// Call directly before sending text. If it returns false, do not send.
    func commit() -> Bool {
        state.withLock { state in
            guard !state.isOverdue else { return false }
            state.isCommitted = true
            return true
        }
    }

    /// The app certainly ignored the text, so waiting can be given up again.
    func withdraw() { state.withLock { $0.isCommitted = false } }

    /// Call when time is up. Returns true if the text was not sent and now never
    /// will be. If false, the attempt is almost done and will report itself.
    func giveUp() -> Bool {
        state.withLock { state in
            state.isOverdue = true
            return !state.isCommitted
        }
    }
}
