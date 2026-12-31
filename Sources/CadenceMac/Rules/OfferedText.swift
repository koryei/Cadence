import Synchronization

/// Text on the clipboard that is only handed over when an app asks for it, so that
/// Cadence knows whether a paste has happened yet.
///
/// Another app can be slow to paste. Giving the clipboard back before it has read the
/// text would make it paste whatever the user had copied before.
final class OfferedText: Sendable {
    let text: String

    private struct State {
        var takenAt: ContinuousClock.Instant?
        var isWithdrawn = false
    }
    private let state = Mutex(State())

    init(_ text: String) { self.text = text }

    /// When an app first asked for the text.
    var takenAt: ContinuousClock.Instant? { state.withLock { $0.takenAt } }

    /// Call when an app asks. After `withdraw` it gets nothing.
    func take(at now: ContinuousClock.Instant = .now) -> String {
        state.withLock { state in
            guard !state.isWithdrawn else { return "" }
            if state.takenAt == nil { state.takenAt = now }
            return text
        }
    }

    /// Returns true if nobody took the text and now nobody ever will. If false, an app
    /// already has it. The two exclude each other, so a paste that was reported as
    /// failed can never arrive later.
    func withdraw() -> Bool {
        state.withLock { state in
            guard state.takenAt == nil else { return false }
            state.isWithdrawn = true
            return true
        }
    }
}

/// How long the clipboard stays borrowed for a paste.
enum ClipboardLoan {
    /// Clipboard managers may take the text before the other app does, so one second
    /// is kept in any case.
    static let shortest = Duration.seconds(1)
    /// Some apps read the clipboard more than once for one paste.
    static let afterTaken = Duration.milliseconds(300)
    /// An app that hangs for longer than this pastes what the user had copied. Until
    /// then the user cannot paste that either, so it must not be much longer.
    static let longest = Duration.seconds(10)

    static func isOver(age: Duration, sinceTaken: Duration?) -> Bool {
        guard let sinceTaken else { return age >= longest }
        return age >= shortest && sinceTaken >= afterTaken
    }
}
