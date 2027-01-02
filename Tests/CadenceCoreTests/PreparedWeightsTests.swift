import Foundation
import Synchronization
import Testing

@testable import CadenceCore

/// The real engine's own checks of the file are tested in `engine/test_session.py`.
/// Here a stand-in follows the same rules, to test what Cadence does around them.
@Suite(.timeLimit(.minutes(1)))
struct PreparedWeightsTests {
    /// A prepared file "fits" if it repeats the model. `prepare` notes each run, and
    /// takes for ever while a file called "slow" exists. Answers from the older model
    /// say so.
    private static let script = #"""
        #!/bin/sh
        folder=$(dirname "$2")
        if [ "$1" = prepare ]; then
          echo run >> "$folder/runs"
          echo half > "$3.partial"
          [ -e "$folder/slow" ] && exec sleep 600
          [ -e "$folder/fails" ] && { rm "$3.partial"; exit 1; }
          cp "$2" "$3.partial" && mv "$3.partial" "$3"
          exit
        fi
        weights=copied
        [ -n "$3" ] && [ -e "$3" ] && cmp -s "$2" "$3" && weights=mapped
        [ -e "$folder/dies-mapped" ] && [ $weights = mapped ] && exit 1
        text=$weights
        [ "$(basename "$2")" = ggml-older.bin ] && text="older $weights"
        echo "{\"event\":\"ready\",\"weights\":\"$weights\"}"
        while read -r verb id path; do
          [ -e "$folder/crashes-mapped" ] && [ $weights = mapped ] && exit 1
          echo "{\"event\":\"result\",\"id\":$id,\"text\":\"$text\",\"no_speech\":0,\"hit_limit\":false}"
        done
        """#

    private let folder: TemporaryFolder
    private let clock = ManualClock()
    private let model, file, older: URL

    init() throws {
        folder = try TemporaryFolder()
        model = folder.url.appendingPathComponent("ggml-test.en.bin")
        file = folder.url.appendingPathComponent("ggml-test.en.prepared")
        older = folder.url.appendingPathComponent("ggml-older.bin")
        try Data("model one".utf8).write(to: model)
        let engine = folder.url.appendingPathComponent("engine")
        try Data(Self.script.utf8).write(to: engine)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: engine.path)
    }

    private func weights(free: Int = .max) -> PreparedWeights {
        PreparedWeights(
            executable: folder.url.appendingPathComponent("engine"), model: model, standIn: older,
            clock: clock, freeSpace: { _ in free })
    }

    private func put(_ text: String, at name: String) throws {
        try Data(text.utf8).write(to: folder.url.appendingPathComponent(name))
    }

    private func has(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.url.appendingPathComponent(name).path)
    }

    private var runs: Int {
        let runs = try? String(contentsOf: folder.url.appendingPathComponent("runs"), encoding: .utf8)
        return runs?.split(separator: "\n").count ?? 0
    }

    /// Lets time pass until it happens. Not for use during a request, which would
    /// run into its time limit.
    private func eventually(_ condition: () -> Bool) async throws {
        for _ in 0..<1_000 {
            clock.advance(by: PreparedWeights.quietTime)
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("It never happened")
    }

    /// Long enough for anything that is going to happen.
    private func letTimePass() async throws {
        for _ in 0..<20 {
            clock.advance(by: PreparedWeights.quietTime)
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Which weights a dictation used, in the stand-in's words.
    private func dictate(_ weights: PreparedWeights) async throws -> String {
        let engine = try weights.startEngine()
        defer { engine.stop() }
        return try await engine.transcribe(model, timeout: .seconds(10)).text
    }

    private func prepare(_ weights: PreparedWeights) async throws {
        weights.prepareSoon()
        try await eventually { fits }
    }

    private var fits: Bool {
        (try? Data(contentsOf: file)).map { $0 == (try? Data(contentsOf: model)) } ?? false
    }

    @Test func dictationWorksBeforeAndAfterTheFileIsMade() async throws {
        let weights = weights()
        #expect(try await dictate(weights) == "copied")
        try await prepare(weights)
        #expect(try await dictate(weights) == "mapped")
    }

    @Test(arguments: ["", "model o", "model for another version"])
    func aFileThatDoesNotFitIsIgnoredAndRenewed(contents: String) async throws {
        try put(contents, at: file.lastPathComponent)
        let weights = weights()
        #expect(try await dictate(weights) == "copied")
        // The useless file does not take up space until the new one is made.
        #expect(!has(file.lastPathComponent))
        try await eventually { fits }
        #expect(try await dictate(weights) == "mapped")
    }

    @Test func aKeyPressEndsThePreparationAndItIsDoneLater() async throws {
        try put("", at: "slow")
        let weights = weights()
        weights.prepareSoon()
        try await eventually { has("ggml-test.en.prepared.partial") }
        #expect(try await dictate(weights) == "copied")
        #expect(!has(file.lastPathComponent))

        try FileManager.default.removeItem(at: folder.url.appendingPathComponent("slow"))
        try await eventually { fits }
        #expect(runs == 2)
        #expect(!has("ggml-test.en.prepared.partial"))
    }

    @Test func nothingIsPreparedWhileAnEngineRuns() async throws {
        let weights = weights()
        let engine = try weights.startEngine()
        weights.prepareSoon()
        try await letTimePass()
        #expect(runs == 0)
        engine.stop()
        try await eventually { fits }
    }

    @Test func withoutEnoughSpaceNothingIsWritten() async throws {
        let weights = weights(free: PreparedWeights.spaceToLeave)
        weights.prepareSoon()
        try await letTimePass()
        #expect(runs == 0)
        #expect(try await dictate(weights) == "copied")
    }

    /// A disk that fills up meanwhile must not lead to a new attempt every time.
    @Test func aFailedPreparationIsNotRepeatedAfterEveryDictation() async throws {
        try put("", at: "fails")
        let weights = weights()
        weights.prepareSoon()
        try await eventually { runs == 1 }
        for _ in 1...3 {
            try await letTimePass()
            #expect(try await dictate(weights) == "copied")
        }
        try await letTimePass()
        #expect(runs == 1)
    }

    /// The second attempt is the one `DictationSession` makes after any failure.
    @Test(arguments: ["dies-mapped", "crashes-mapped"])
    func afterAnEngineFailureTheNextOneLoadsNormally(failure: String) async throws {
        let weights = weights()
        try await prepare(weights)
        try put("", at: failure)
        await #expect(throws: EngineError.exited) { try await dictate(weights) }
        #expect(try await dictate(weights) == "copied")
        #expect(!has(file.lastPathComponent))
    }

    @Test func filesOfFormerModelsAreRemoved() async throws {
        try put("old", at: "ggml-old.prepared")
        try put("old", at: "ggml-old.prepared.partial")
        try put("keep", at: "ggml-old.bin")
        try await prepare(weights())
        #expect(!has("ggml-old.prepared"))
        #expect(!has("ggml-old.prepared.partial"))
        #expect(has("ggml-old.bin"))
    }

    /// Somebody updates Cadence, and the new model is still on its way.
    @Test func theOlderModelIsUsedUntilTheNewOneIsReady() async throws {
        try put("model zero", at: "ggml-older.bin")
        try put("model zero", at: "ggml-older.prepared")
        let arrived = try Data(contentsOf: model)
        try FileManager.default.removeItem(at: model)
        let weights = weights()
        #expect(try await dictate(weights) == "older mapped")
        try arrived.write(to: model)
        // Downloaded, but slow to load until it is prepared.
        #expect(try await dictate(weights) == "older mapped")
        try await prepare(weights)
        #expect(try await dictate(weights) == "mapped")
        #expect(has("ggml-older.prepared"))
    }

    /// For example on a Mac whose memory is too small for the new model.
    @Test func theOlderModelStepsInWhenTheNewOneFails() async throws {
        try put("model zero", at: "ggml-older.bin")
        let weights = weights()
        try await prepare(weights)
        try put("", at: "crashes-mapped")
        await #expect(throws: EngineError.exited) { try await dictate(weights) }
        #expect(try await dictate(weights) == "older copied")
    }

    /// Ultra Fast's model loads quickly by itself, so it serves as soon as it is there.
    @Test func aQuickModelServesAtOnceAndItsStandInOnlyUntilItArrives() async throws {
        try put("model zero", at: "ggml-older.bin")
        let arrived = try Data(contentsOf: model)
        try FileManager.default.removeItem(at: model)
        let weights = weights()
        weights.use(model: model, standIn: older, waitsForFile: false)
        #expect(try await dictate(weights) == "older copied")
        try arrived.write(to: model)
        #expect(try await dictate(weights) == "copied")
    }

    @Test func switchingModelsUsesTheOtherOneAndKeepsWhatWasPrepared() async throws {
        try put("model zero", at: "ggml-older.bin")
        let weights = weights()
        try await prepare(weights)
        weights.use(model: older, standIn: model, waitsForFile: false)
        try await eventually { has("ggml-older.prepared") }
        #expect(try await dictate(weights) == "older mapped")
        weights.use(model: model, standIn: older, waitsForFile: true)
        #expect(try await dictate(weights) == "mapped")
    }

    @Test func switchingModelsEndsThePreparationOfTheFormerOne() async throws {
        try put("model zero", at: "ggml-older.bin")
        try put("", at: "slow")
        let weights = weights()
        weights.prepareSoon()
        try await eventually { has("ggml-test.en.prepared.partial") }
        try FileManager.default.removeItem(at: folder.url.appendingPathComponent("slow"))
        weights.use(model: older, standIn: model, waitsForFile: false)
        try await eventually { has("ggml-older.prepared") }
        #expect(!has(file.lastPathComponent))
        #expect(!has("ggml-test.en.prepared.partial"))
    }

    /// A dictation that replaces its engine must not change models halfway.
    @Test func anEngineStarterKeepsTheModelItWasTakenFor() async throws {
        try put("model zero", at: "ggml-older.bin")
        let weights = weights()
        // Nothing is prepared here, so the chosen model must not wait for a file.
        weights.use(model: model, standIn: older, waitsForFile: false)
        let start = weights.engineStarter()
        weights.use(model: older, standIn: model, waitsForFile: false)
        let engine = try start()
        defer { engine.stop() }
        #expect(try await engine.transcribe(model, timeout: .seconds(10)).text == "copied")
        #expect(try await dictate(weights) == "older copied")
    }

    @Test func quittingEndsThePreparation() async throws {
        try put("", at: "slow")
        let weights = weights()
        weights.prepareSoon()
        try await eventually { runs == 1 }
        weights.stop()
        weights.prepareSoon()
        try await letTimePass()
        #expect(runs == 1)
        #expect(!has(file.lastPathComponent))
    }
}
