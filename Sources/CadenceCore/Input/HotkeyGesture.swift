/// Turns presses of one key into dictation commands.
///
/// - Hold the key to talk, let go to finish.
/// - Tap twice to talk hands-free, tap once more to finish.
/// - Press Esc to cancel.
///
/// Recording starts on the very first press, before it is clear which gesture
/// this will be. Waiting to find out would cost the person their first word.
///
/// This type only decides. It has no timer: when `deadline` is set, the caller
/// sends `.timeout` at that time. Times are seconds since any fixed moment.
public struct HotkeyGesture: Sendable {
    public enum Event: Sendable {
        case down
        case up
        /// Any other key or modifier went down.
        case otherKey
        case escape
        /// The time in `deadline` has passed.
        case timeout
        /// The Mac is about to sleep or the user is switching away.
        case interrupted
    }

    public enum Action: Sendable, Equatable {
        case start
        case finish
        /// Recording carries on without the key being held.
        case handsFree
        case cancel(Cancellation)
    }

    public enum Cancellation: Sendable, Equatable {
        /// Worth confirming, because the person may have been speaking.
        case byUser
        /// The key was part of a shortcut or a special character such as "é", so
        /// there was no dictation and nothing should be shown.
        case typing
        /// One short tap, which does nothing by itself.
        case singleTap
    }

    /// Anything shorter is a tap. The session also treats such recordings as
    /// accidental.
    static let longestTap = 0.3
    /// How soon the second tap must follow the first.
    static let longestGap = 0.3
    /// After holding the key this long, the person is talking and not typing.
    static let longestShortcut = 1.0

    private enum State: Equatable {
        case idle
        case held(since: Double)
        case tapped(first: Double, until: Double)
        case heldAgain(first: Double, since: Double)
        /// `closing` is true while the key is down for what may be the last tap.
        case handsFree(closing: Bool)
    }

    private var state = State.idle

    public init() {}

    /// True from the first press until the dictation is finished or cancelled.
    public var isActive: Bool { state != .idle }

    /// True while the key should physically be down.
    public var isHolding: Bool {
        switch state {
        case .held, .heldAgain, .handsFree(closing: true): true
        case .idle, .tapped, .handsFree(closing: false): false
        }
    }

    public var deadline: Double? {
        if case .tapped(_, let until) = state { until } else { nil }
    }

    /// Forgets the current gesture, for example because the microphone failed.
    /// Letting go of the key afterwards does nothing.
    public mutating func reset() { state = .idle }

    public mutating func handle(_ event: Event, at time: Double) -> Action? {
        switch (state, event) {
        case (.idle, .down):
            state = .held(since: time)
            return .start
        case (.idle, _):
            return nil

        case (_, .escape):
            return end(.cancel(.byUser))
        case (_, .interrupted):
            return end(.finish)

        case (.held(let start), .up):
            guard time - start < Self.longestTap else { return end(.finish) }
            state = .tapped(first: start, until: time + Self.longestGap)
            return nil
        case (.held(let start), .otherKey), (.heldAgain(let start, _), .otherKey),
            (.tapped(let start, _), .otherKey):
            return end(.cancel(time - start < Self.longestShortcut ? .typing : .byUser))

        case (.tapped(let first, _), .down):
            // Even if the timeout is overdue on a busy Mac, the first tap is
            // still being recorded, so carry on with it.
            state = .heldAgain(first: first, since: time)
            return nil
        case (.tapped, .timeout):
            return end(.cancel(.singleTap))

        case (.heldAgain(_, let since), .up):
            // Someone who holds the second press is simply holding to talk.
            guard time - since < Self.longestTap else { return end(.finish) }
            state = .handsFree(closing: false)
            return .handsFree

        case (.handsFree, .down):
            state = .handsFree(closing: true)
            return nil
        case (.handsFree, .otherKey):
            // Typing is fine while hands-free, including with this very key.
            state = .handsFree(closing: false)
            return nil
        case (.handsFree(closing: true), .up):
            return end(.finish)

        case (.held, .down), (.heldAgain, .down):
            // The release was never reported, which happens while a password
            // field has the keyboard. Finish what was recorded.
            return end(.finish)

        case (_, .up), (_, .timeout):
            return nil
        }
    }

    private mutating func end(_ action: Action) -> Action {
        state = .idle
        return action
    }
}
