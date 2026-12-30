import Synchronization

/// Passes audio from the system's audio thread to an ordinary one.
///
/// The audio thread must never wait: if it is late, sound is lost. So it only
/// copies numbers into memory that already exists, without locks. One thread
/// writes and one thread reads; more than that would not be safe.
///
/// `@unchecked Sendable`: the two counters decide which side may touch which
/// part of the memory.
///
/// The benchmark in `bench/` times this, which is the only reason it is not
/// internal.
@_spi(Benchmark)
public final class SampleRing: @unchecked Sendable {
    private let capacity: Int
    private let storage: UnsafeMutablePointer<Float>
    /// Totals since the start. They never wrap around in practice.
    private let written = Atomic(0)
    private let taken = Atomic(0)
    private let lost = Atomic(0)

    public init(capacity: Int) {
        self.capacity = capacity
        storage = .allocate(capacity: capacity)
        storage.initialize(repeating: 0, count: capacity)
    }

    deinit { storage.deallocate() }

    /// Samples dropped because nobody read for too long.
    public var lostSamples: Int { lost.load(ordering: .relaxed) }

    /// For the audio thread.
    public func write(_ count: Int, _ sample: (Int) -> Float) {
        let start = written.load(ordering: .relaxed)
        let free = capacity - (start - taken.load(ordering: .acquiring))
        let accepted = min(count, free)
        for index in 0..<accepted { storage[(start + index) % capacity] = sample(index) }
        written.store(start + accepted, ordering: .releasing)
        if accepted < count { lost.wrappingAdd(count - accepted, ordering: .relaxed) }
    }

    /// For the reading thread. Returns everything written so far.
    public func takeAll() -> [Float] {
        let start = taken.load(ordering: .relaxed)
        let end = written.load(ordering: .acquiring)
        let samples = (start..<end).map { storage[$0 % capacity] }
        taken.store(end, ordering: .releasing)
        return samples
    }
}
