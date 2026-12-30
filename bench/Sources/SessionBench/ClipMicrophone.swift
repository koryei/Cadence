import CadenceCore
import Foundation
import Synchronization

/// Plays a clip as if someone were speaking it into a microphone, then lets go
/// of the key. Playing in real time matters: the engine loads, and pauses are
/// transcribed, while the person is still talking.
final class ClipMicrophone: AudioSource {
    /// Microphones deliver sound in small pieces; 20 ms is typical.
    private static let pieceLength = AudioFormat.sampleRate / 50

    private let clip = Mutex<[Int16]>([])
    private let stream = Mutex<AsyncThrowingStream<[Int16], any Error>.Continuation?>(nil)
    private let whenSpoken = Mutex<@Sendable () -> Void>({})

    func load(_ samples: [Int16], whenSpoken action: @escaping @Sendable () -> Void) {
        clip.withLock { $0 = samples }
        whenSpoken.withLock { $0 = action }
    }

    func start() throws -> AsyncThrowingStream<[Int16], any Error> {
        let (audio, continuation) = AsyncThrowingStream.makeStream(of: [Int16].self)
        stream.withLock { $0 = continuation }
        let samples = clip.withLock { $0 }
        let releaseKey = whenSpoken.withLock { $0 }

        Task.detached(priority: .userInitiated) {
            let clock = ContinuousClock()
            let start = clock.now
            var played = 0
            while played < samples.count {
                let end = min(played + Self.pieceLength, samples.count)
                // Sound arrives only once it has been spoken. Waiting for a fixed
                // moment, not a fixed time, keeps small delays from adding up.
                try? await clock.sleep(until: start + .seconds(AudioFormat.seconds(end)), tolerance: .zero)
                continuation.yield(Array(samples[played..<end]))
                played = end
            }
            releaseKey()
        }
        return audio
    }

    func stop() {
        stream.withLock { stream in
            stream?.finish()
            stream = nil
        }
    }
}

/// Accepts the text without a window, so only Cadence's own work is timed.
struct AcceptingInserter: TextInserter {
    func insert(_ text: String) async -> InsertionResult { .inserted }
}
