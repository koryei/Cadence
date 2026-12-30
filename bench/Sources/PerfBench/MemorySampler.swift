import BenchCore
import Foundation
import Synchronization

/// Reads the memory of a worker and its engines every two milliseconds, from
/// outside, so that the reading does not add to what is read.
final class MemorySampler: Sendable {
    private struct State {
        var samples: [MemorySample] = []
        var isStopping = false
    }
    private let state = Mutex(State())
    private let finished = DispatchSemaphore(value: 0)

    init(worker: Int32) {
        let thread = Thread { [self] in
            while !state.withLock({ $0.isStopping }) {
                if let sample = Self.sample(worker) { state.withLock { $0.samples.append(sample) } }
                usleep(2_000)
            }
            finished.signal()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Waits until the last engine is gone, then returns everything seen.
    func finish() -> [MemorySample] {
        let deadline = Clock.now + 3_000_000_000
        while state.withLock({ $0.samples.last?.engines.isEmpty == false }), Clock.now < deadline { usleep(2_000) }
        state.withLock { $0.isStopping = true }
        finished.wait()
        // Lets this be called again, for example to clean up after an error.
        finished.signal()
        return state.withLock { $0.samples }
    }

    /// The worker starts no programs except engines, so its children are those.
    private static func sample(_ worker: Int32) -> MemorySample? {
        let now = Clock.now
        let engines = ProcessMemoryReader.children(of: worker).compactMap(ProcessMemoryReader.read)
        return ProcessMemoryReader.read(worker).map { MemorySample(at: now, host: $0, engines: engines) }
    }
}
