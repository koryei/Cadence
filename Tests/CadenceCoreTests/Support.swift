import Foundation
import Synchronization

@testable import CadenceCore

// Stand-ins for the microphone, cursor, engine and time.

struct TestFailure: Error {}

/// Time that moves only when a test says so.
final class ManualClock: DictationClock {
    private struct State {
        var now = Duration.zero
        var date = Date(timeIntervalSince1970: 1_800_000_000)
        var sleepers: [UUID: (wake: Duration, continuation: CheckedContinuation<Void, any Error>)] = [:]
        var cancelled: Set<UUID> = []
    }
    private let state = Mutex(State())
    private let (sleeps, sleepStarted) = AsyncStream.makeStream(of: Void.self)

    var now: Duration { state.withLock { $0.now } }
    var date: Date { state.withLock { $0.date } }

    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.now += duration
            state.date += duration / .seconds(1)
            let due = state.sleepers.filter { $0.value.wake <= state.now }
            due.keys.forEach { state.sleepers[$0] = nil }
            return due.values.map(\.continuation)
        }
        due.forEach { $0.resume() }
    }

    /// Waits until something new has started waiting for time to pass.
    func waitForSleeper() async {
        for await _ in sleeps { return }
    }

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let alreadyCancelled = state.withLock { state in
                    if state.cancelled.contains(id) { return true }
                    state.sleepers[id] = (state.now + duration, continuation)
                    return false
                }
                if alreadyCancelled { continuation.resume(throwing: CancellationError()) }
                sleepStarted.yield()
            }
        } onCancel: {
            let sleeper = state.withLock { state in
                state.cancelled.insert(id)
                return state.sleepers.removeValue(forKey: id)
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }
}

final class FakeMicrophone: AudioSource {
    private let stream = Mutex<AsyncThrowingStream<[Int16], any Error>.Continuation?>(nil)
    /// Audio still inside the microphone when recording stops.
    let tail = Mutex<[Int16]>([])
    let isBroken: Bool

    init(isBroken: Bool = false) { self.isBroken = isBroken }

    func start() throws -> AsyncThrowingStream<[Int16], any Error> {
        if isBroken { throw TestFailure() }
        let (audio, continuation) = AsyncThrowingStream<[Int16], any Error>.makeStream()
        stream.withLock { $0 = continuation }
        return audio
    }

    var isOn: Bool { stream.withLock { $0 != nil } }

    func hear(_ samples: [Int16]) {
        // Real microphones deliver small pieces.
        for start in Swift.stride(from: 0, to: samples.count, by: 1_600) {
            let piece = Array(samples[start..<min(start + 1_600, samples.count)])
            _ = stream.withLock { $0?.yield(piece) }
        }
    }

    func fail() { stream.withLock { $0?.finish(throwing: TestFailure()) } }

    func stop() {
        let last = tail.withLock { $0 }
        stream.withLock {
            if !last.isEmpty { $0?.yield(last) }
            $0?.finish()
            $0 = nil
        }
    }
}

final class FakeInserter: TextInserter {
    let inserted = Mutex<[String]>([])
    /// Answers for the next phrases of a live stream. Afterwards all are typed.
    let phraseResults = Mutex<[PhraseResult]>([])
    let result: InsertionResult
    let beforeInserting: @Sendable () async -> Void

    init(
        _ result: InsertionResult = .inserted,
        beforeInserting: @escaping @Sendable () async -> Void = {}
    ) {
        self.result = result
        self.beforeInserting = beforeInserting
    }

    func insert(_ text: String) async -> InsertionResult {
        await beforeInserting()
        inserted.withLock { $0.append(text) }
        return result
    }

    func insertPhrase(
        _ text: String, into app: Int32, permit: TypingPermit
    ) async -> PhraseResult {
        await beforeInserting()
        guard permit.ifValid({ true }) else { return .notSent(.rejectedByApp) }
        let answer = phraseResults.withLock { $0.isEmpty ? .inserted : $0.removeFirst() }
        if answer == .inserted, app == 7 { inserted.withLock { $0.append(text) } }
        return answer
    }
}

/// An engine whose every answer is decided by the test.
final class FakeEngine: SpeechEngine {
    struct Request: Sendable {
        let engine: FakeEngine
        /// Length of the WAV as its header states it, which is what a real
        /// engine would go by.
        let sampleCount: Int
        fileprivate let answer: AsyncStream<Result<Transcript, EngineError>>.Continuation

        func reply(_ text: String, hitLimit: Bool = false, noSpeech: Double = 0) {
            answer.yield(
                .success(
                    Transcript(text: text, noSpeechProbability: noSpeech, hitLimit: hitLimit)))
        }
        func fail(_ error: EngineError) { answer.yield(.failure(error)) }
    }

    let hearsClauses = true
    private let requests: AsyncStream<Request>.Continuation
    private let pending = Mutex<[AsyncStream<Result<Transcript, EngineError>>.Continuation]>([])
    private let stopped = Mutex(false)
    var isStopped: Bool { stopped.withLock { $0 } }
    var wasAsked: Bool { pending.withLock { !$0.isEmpty } }

    init(requests: AsyncStream<Request>.Continuation) { self.requests = requests }

    func waitUntilReady() async throws {}

    func transcribe(_ recording: URL, timeout: Duration) async throws -> Transcript {
        guard !isStopped else { throw EngineError.stopped }
        let count = try statedSampleCount(recording)
        let (answers, answer) = AsyncStream<Result<Transcript, EngineError>>.makeStream()
        pending.withLock { $0.append(answer) }
        requests.yield(Request(engine: self, sampleCount: count, answer: answer))
        if isStopped { answer.yield(.failure(.stopped)) }
        for await result in answers { return try result.get() }
        throw EngineError.stopped
    }

    /// Abandoned drafts go on until the test answers them, as with an engine that was quicker.
    let abandonedDrafts = Mutex(0)
    func draft(_ recording: URL, timeout: Duration) async throws -> Transcript {
        try await transcribe(recording, timeout: timeout)
    }
    func abandonDraft() { abandonedDrafts.withLock { $0 += 1 } }
    let warmed = Mutex(0)
    func keepWarm() { warmed.withLock { $0 += 1 } }

    func stop() {
        stopped.withLock { $0 = true }
        pending.withLock { $0 }.forEach { $0.yield(.failure(.stopped)) }
    }
}

/// The length a WAV header claims, checked against the real file size.
func statedSampleCount(_ url: URL) throws -> Int {
    let data = try Data(contentsOf: url)
    guard data.count >= 44, data.prefix(4) == Data("RIFF".utf8) else { throw TestFailure() }
    let stated = data[40..<44].reversed().reduce(0) { $0 << 8 | Int($1) }
    guard stated == data.count - 44 else { throw TestFailure() }
    return stated / 2
}

// MARK: - Sounds

/// Repeatable noise. `level` is in decibels, as in `SilenceTracker`.
func noise(_ seconds: Double, level: Double) -> [Int16] {
    var seed: UInt64 = 42
    // Evenly spread noise is quieter than its peak by a factor of √3.
    let peak = pow(10, level / 20) * 32_768 * 3.0.squareRoot()
    return (0..<Int(seconds * 16_000)).map { _ in
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let value = Double(seed >> 33) / Double(UInt32.max >> 1) * 2 - 1
        return Int16(max(-32_767, min(32_767, value * peak)))
    }
}
func speech(_ seconds: Double) -> [Int16] { noise(seconds, level: -25) }
/// What a microphone delivers while it is still starting.
func nothing(_ seconds: Double) -> [Int16] { [Int16](repeating: 0, count: Int(seconds * 16_000)) }
func room(_ seconds: Double) -> [Int16] { noise(seconds, level: -60) }
/// Barely louder than the room, like a trailing "...please".
func quietWord(_ seconds: Double = 0.3) -> [Int16] { noise(seconds, level: -52) }

/// A voice in a quiet room: a buzz with overtones whose pitch glides, as in speech.
func voice(_ seconds: Double, level: Double) -> [Int16] {
    var phase = 0.0
    let loudness = pow(10, level / 20) * 32_768
    return zip(room(seconds), 0...).map { noise, index in
        let time = Double(index) / 16_000
        phase += 2 * .pi * (130 + 30 * sin(2 * .pi * 1.5 * time)) / 16_000
        let buzz = (1...6).reduce(0) { $0 + sin(Double($1) * phase) } / 3.0.squareRoot()
        return Int16(max(-32_767, min(32_767, Double(noise) + buzz * loudness)))
    }
}

// MARK: - Files

/// A folder that disappears with the test.
final class TemporaryFolder: Sendable {
    let url: URL
    init() throws {
        // The space matters: the real folder is in "Application Support".
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cadence test \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    func files(_ type: String) -> [URL] {
        let all = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil)
        return (all ?? []).filter { $0.pathExtension == type }
    }

    /// What would be on disk if Cadence were killed at this instant.
    func copy() throws -> TemporaryFolder {
        let copy = try TemporaryFolder()
        try FileManager.default.removeItem(at: copy.url)
        try FileManager.default.copyItem(at: url, to: copy.url)
        return copy
    }
}

func permissions(_ url: URL) throws -> Int? {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return (attributes[.posixPermissions] as? NSNumber)?.intValue
}
