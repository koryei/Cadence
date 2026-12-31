import Foundation
import Synchronization

// What the Mac layer supplies. Tests supply stand-ins for the same interfaces.

/// The microphone.
public protocol AudioSource: Sendable {
    /// Starts capturing and returns at once. The stream delivers 16 kHz mono
    /// samples in order. It throws if the microphone fails part-way through,
    /// for example because it was unplugged; what came before is still used.
    func start() throws -> AsyncThrowingStream<[Int16], any Error>

    /// Stops capturing. The source must deliver everything it has captured and
    /// then finish the stream, because Cadence waits for the end of the stream
    /// so that the last syllable is not cut off.
    func stop()
}

/// Puts text at the cursor.
public protocol TextInserter: Sendable {
    /// Must always return, even when the other app has stopped responding.
    func insert(_ text: String) async -> InsertionResult

    // For Live Stream Mode, which types again and again while the person may move on.

    /// Types one phrase, but only if `app`, a process number, has the keyboard and the
    /// permit is still valid at the moment of sending.
    func insertPhrase(_ text: String, into app: Int32, permit: TypingPermit) async -> PhraseResult
}

/// Lets a cancelled session take back a phrase that is on its way to being typed.
public final class TypingPermit: Sendable {
    private let isValid = Mutex(true)

    public init() {}

    public func revoke() { isValid.withLock { $0 = false } }

    /// Decides to send. Revoking cannot come in between.
    public func ifValid(_ commit: () -> Bool) -> Bool {
        isValid.withLock { $0 && commit() }
    }
}

/// For inserters that have only one place to write to, as in tests and benchmarks.
extension TextInserter {
    public func insertPhrase(
        _ text: String, into app: Int32, permit: TypingPermit
    ) async -> PhraseResult {
        switch await insert(text) {
        case .inserted: .inserted
        case .notInserted(let reason): .uncertain(reason)
        }
    }
}

public enum PhraseResult: Sendable, Equatable {
    case inserted
    /// Certainly nothing was typed, so it is safe to try again later.
    case notSent(InsertionFailure)
    /// The text may have arrived. Sending it again could write it twice.
    case uncertain(InsertionFailure)
}

public enum InsertionResult: Sendable, Equatable {
    case inserted
    case notInserted(InsertionFailure)
}

public enum InsertionFailure: String, Sendable, Codable {
    case noTextField
    case permissionMissing
    case rejectedByApp
    /// Live Stream Mode only types into the app it was started in.
    case otherAppInFront
}

/// Time, passed in so that tests never have to wait for real.
public protocol DictationClock: Sendable {
    /// Time since some fixed moment. It never jumps when the user or the
    /// network changes the computer's clock, so differences can be trusted.
    var now: Duration { get }
    /// The calendar date, for history entries only.
    var date: Date { get }
    func sleep(for duration: Duration) async throws
}

public struct SystemClock: DictationClock {
    private let start = ContinuousClock.now

    public init() {}

    public var now: Duration { ContinuousClock.now - start }
    public var date: Date { Date() }

    public func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration, clock: .continuous)
    }
}
