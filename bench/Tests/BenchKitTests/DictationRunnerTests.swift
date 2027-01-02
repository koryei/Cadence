import BenchCore
import CadenceCore
import Foundation
import Synchronization
import Testing
@testable import BenchKit

/// Answers with how many tenths of a second it was given, after a set time.
private final class PretendEngine: SpeechEngine {
    let delay: Duration
    let requests = Mutex<[Int]>([])
    let hearsClauses = true
    init(delay: Duration) { self.delay = delay }

    func waitUntilReady() async throws {}
    func transcribe(_ recording: URL, timeout: Duration) async throws -> Transcript {
        let count = try WavFile.samples(of: recording).count
        requests.withLock { $0.append(count) }
        try await Task.sleep(for: delay)
        return Transcript(text: "heard \(count / 1600) tenths")
    }
    func draft(_ recording: URL, timeout: Duration) async throws -> Transcript {
        try await transcribe(recording, timeout: timeout)
    }
    func abandonDraft() {}
    func keepWarm() {}
    func stop() {}
}

private final class Bench: Sendable {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("runner-test-\(UUID().uuidString)")
    let engines = Mutex<[PretendEngine]>([])

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    /// Tones and pauses, in tenths of a second, over a faint hiss.
    func clip(_ name: String, _ parts: (tenths: Int, isLoud: Bool)...) throws -> WorkerCommand.ClipFile {
        let url = folder.appendingPathComponent("\(name).wav")
        let file = try RecordingFile(creating: url)
        for part in parts {
            try file.append((0..<part.tenths * 1600).map { index in
                let hiss = Double((index * 7919) % 13 - 6)
                return Int16(hiss + (part.isLoud ? 6000 * sin(Double(index) * 0.2) : 0))
            })
        }
        try file.finish()
        return .init(id: name, path: url.path)
    }

    func runner(delay: Duration) throws -> DictationRunner {
        try DictationRunner(
            startEngine: { [self] in
                let engine = PretendEngine(delay: delay)
                engines.withLock { $0.append(engine) }
                return engine
            }, field: NoField(), folder: folder.appendingPathComponent("history"))
    }
}

@Test func everyStageOfADictationIsTimedInOrder() async throws {
    let bench = try Bench()
    let clip = try bench.clip("one", (5, true))
    let trace = try #require(try await bench.runner(delay: .milliseconds(30)).run(WorkerCommand(.dictate, clips: [clip])).first)
    let moments = [
        trace.pressedAt, trace.microphoneStartedAt, trace.engineLaunchedAt, trace.releasedAt,
        trace.engineCalls.last?.startedAt, trace.engineCalls.last?.endedAt, trace.cleanUpStartedAt,
        trace.cleanUpEndedAt, trace.insertStartedAt, trace.visibleAt,
    ]
    #expect(moments.allSatisfy { $0 != nil })
    #expect(moments.compactMap { $0 } == moments.compactMap { $0 }.sorted())
    #expect(trace.heardText == "heard 5 tenths" && trace.insertedText != nil)
    let stages = StageTimes(trace)
    #expect(try #require(stages.transcribe) >= 30)
    #expect(try #require(stages.save) > 0 && #require(stages.releaseToAudioWritten) > 0)
    // The key was held for as long as the clip lasts.
    #expect(try #require(trace.releasedAt) - trace.pressedAt >= 500_000_000)
}

/// The next key press comes while the last text is still being prepared. Nothing may be lost,
/// and every moment must be noted for the right dictation.
@Test func aPressWhileCadenceIsBusyIsRecordedAndWaitsItsTurn() async throws {
    let bench = try Bench()
    let clips = [try bench.clip("one", (4, true)), try bench.clip("two", (5, true)), try bench.clip("three", (6, true))]
    let traces = try await bench.runner(delay: .milliseconds(200)).run(WorkerCommand(.dictate, clips: clips, gapMs: 0))
    #expect(traces.map(\.clip) == ["one", "two", "three"])
    #expect(traces.map(\.heardText) == ["heard 4 tenths", "heard 5 tenths", "heard 6 tenths"])
    #expect(traces.allSatisfy { $0.engineLaunches == 1 && $0.engineCalls.count == 1 })
    for (earlier, later) in zip(traces, traces.dropFirst()) {
        // Never two engines at once, and the texts arrive in the order they were spoken.
        #expect(try #require(earlier.visibleAt) <= #require(later.engineLaunchedAt))
        // The microphone did not wait for that.
        #expect(try #require(later.microphoneStartedAt) < #require(earlier.visibleAt))
    }
}

@Test func burstsFarEnoughApartAllArrive() async throws {
    let bench = try Bench()
    let clips = [try bench.clip("one", (4, true)), try bench.clip("two", (5, true))]
    let traces = try await bench.runner(delay: .milliseconds(5)).run(WorkerCommand(.dictate, clips: clips, gapMs: 300))
    #expect(traces.map(\.heardText) == ["heard 4 tenths", "heard 5 tenths"])
}

/// Accuracy runs feed sound quickly. Drafts must still be made at the same
/// places and used in the same cases, or the scores would be for other text.
@Test func theFastPaceMakesTheSameDraftsAsSpeaking() async throws {
    let bench = try Bench()
    let clips = [
        try bench.clip("pause at the end", (8, true), (6, false)),
        try bench.clip("pause in the middle", (8, true), (6, false), (8, true)),
    ]
    for clip in clips {
        var texts: [String?] = [], drafts: [Bool] = []
        for pace in [WorkerCommand.Pace.spoken, .fast] {
            let trace = try await bench.runner(delay: .milliseconds(60)).run(WorkerCommand(.dictate, clips: [clip], pace: pace))[0]
            texts.append(trace.heardText)
            drafts.append(trace.app.usedDraft)
        }
        #expect(texts[0] == texts[1], "\(clip.id)")
        #expect(drafts[0] == drafts[1], "\(clip.id)")
    }
    let requests = bench.engines.withLock { $0.map { $0.requests.withLock { $0.count } } }
    #expect(requests == [1, 1, 2, 2])
}
