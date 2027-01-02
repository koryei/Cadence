import BenchCore
import CadenceCore
import Foundation
import Synchronization

/// Plays a clip as if someone were speaking it into a microphone, then lets go
/// of the key. Playing in real time matters: the engine loads, and pauses are
/// transcribed, while the person is still talking.
public final class ClipMicrophone: AudioSource {
    /// Microphones deliver sound in small pieces; 20 ms is typical.
    private static let pieceLength = AudioFormat.sampleRate / 50
    /// At the fast pace, this much sound at most arrives while Cadence makes a
    /// draft. It is about what a person says in the time a draft really takes,
    /// so drafts cover the same words as at speaking pace.
    private static let soundDuringDraft = 10
    /// If Cadence does not say that it took a piece, carry on at speaking pace.
    private static let longestWait = 20_000_000 as Moment

    private struct Clip {
        var samples: [Int16] = []
        var pace = WorkerCommand.Pace.spoken
        var whenStarted: @Sendable () -> Void = {}
        var whenSpoken: @Sendable () -> Void = {}
    }

    private let clip = Mutex(Clip())
    private let stream = Mutex<AsyncThrowingStream<[Int16], any Error>.Continuation?>(nil)
    private let taken = Mutex(0)
    private let draftsInProgress = Mutex(0)

    public init() {}

    /// - Parameters:
    ///   - whenStarted: called as soon as Cadence asks for sound.
    ///   - whenSpoken: called right after the last piece, to let go of the key.
    public func load(
        _ samples: [Int16], pace: WorkerCommand.Pace = .spoken, whenStarted: @escaping @Sendable () -> Void = {},
        whenSpoken: @escaping @Sendable () -> Void
    ) {
        clip.withLock { $0 = Clip(samples: samples, pace: pace, whenStarted: whenStarted, whenSpoken: whenSpoken) }
        // Here and not in `start`: the first sign comes before the microphone is on.
        taken.withLock { $0 = 0 }
    }

    public func start() throws -> AsyncThrowingStream<[Int16], any Error> {
        let clip = clip.withLock { $0 }
        clip.whenStarted()
        let (audio, continuation) = AsyncThrowingStream.makeStream(of: [Int16].self)
        stream.withLock { $0 = continuation }

        Task.detached(priority: .userInitiated) {
            switch clip.pace {
            case .spoken: await Self.speak(clip.samples, into: continuation)
            case .fast: await self.hurry(clip.samples, into: continuation)
            }
            clip.whenSpoken()
        }
        return audio
    }

    public func stop() {
        stream.withLock { stream in
            stream?.finish()
            stream = nil
        }
    }

    /// Call for every sign that Cadence is listening. The first one is about the
    /// key press itself, and each later one about a piece of sound.
    func noteListening() { taken.withLock { $0 += 1 } }

    /// Call when the engine starts and finishes work while the key is held.
    func noteDraft(isRunning: Bool) { draftsInProgress.withLock { $0 += isRunning ? 1 : -1 } }

    private static func speak(
        _ samples: [Int16], into output: AsyncThrowingStream<[Int16], any Error>.Continuation
    ) async {
        let clock = ContinuousClock()
        let start = clock.now
        var played = 0
        while played < samples.count {
            let end = min(played + pieceLength, samples.count)
            // Sound arrives only once it has been spoken. Waiting for a fixed
            // moment, not a fixed time, keeps small delays from adding up.
            try? await clock.sleep(until: start + .seconds(AudioFormat.seconds(end)), tolerance: .zero)
            output.yield(Array(samples[played..<end]))
            played = end
        }
    }

    /// One piece at a time, each only after Cadence has dealt with the last.
    private func hurry(
        _ samples: [Int16], into output: AsyncThrowingStream<[Int16], any Error>.Continuation
    ) async {
        var piecesDuringDraft = 0
        for (index, start) in stride(from: 0, to: samples.count, by: Self.pieceLength).enumerated() {
            output.yield(Array(samples[start..<min(start + Self.pieceLength, samples.count)]))
            let deadline = Clock.now + Self.longestWait
            while taken.withLock({ $0 }) < index + 2, Clock.now < deadline { await Task.yield() }

            piecesDuringDraft = draftsInProgress.withLock { $0 } > 0 ? piecesDuringDraft + 1 : 0
            while piecesDuringDraft >= Self.soundDuringDraft, draftsInProgress.withLock({ $0 }) > 0 {
                try? await Task.sleep(for: .milliseconds(1))
            }
        }
    }
}

/// Accepts the text without a window, so only Cadence's own work is timed.
public struct AcceptingInserter: TextInserter {
    public init() {}
    public func insert(_ text: String) async -> InsertionResult { .inserted }
}
