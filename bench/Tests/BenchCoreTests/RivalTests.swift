import Foundation
import Testing
@testable import BenchCore

// MARK: - Helpers

private func run(
    _ reference: String, heard: String, ms: Double? = 250, failure: String? = nil, clip: String = "clip"
) -> RivalRun {
    RivalRun(clip: clip, reference: reference, heard: heard, latencyMs: ms, memory: nil, failure: failure)
}

private func app(
    id: String = "cadence", name: String = "Cadence", version: String = "1.0.2",
    processing: RivalAppSettings.Processing = .local, network: String = "home fibre, 200 Mbit/s, Berlin"
) throws -> RivalAppSettings {
    RivalAppSettings(
        id: id, name: name, version: version, bundleIdentifier: "io.github.koryei.\(id)", processing: processing,
        network: network, hotkey: try RivalHotkey("fn"), style: .hold)
}

private func surroundings() throws -> RivalSurroundings {
    RivalSurroundings(
        macModel: "Mac14,5", chip: "Apple M4 Pro", macOS: "15.3.1", app: try app().info, device: "BlackHole 2ch",
        hotkey: "fn", style: .hold, timeoutSeconds: 10, settleSeconds: 1, startedAt: Date(timeIntervalSince1970: 0))
}

// MARK: - Zero edit rate

@Test func aFullStopTheTextDidNotNeedCountsAsOneEdit() {
    let added = ZeroEditScore(reference: "I will call you tomorrow", heard: "I will call you tomorrow.")
    #expect(added.edits == 1)
    #expect(!added.isZero)
    // The same words without the full stop are what zero edits means.
    #expect(ZeroEditScore(reference: "I will call you tomorrow", heard: "I will call you tomorrow").isZero)
    // And a full stop the app dropped is just as visible.
    #expect(ZeroEditScore(reference: "I will call you tomorrow.", heard: "I will call you tomorrow").edits == 1)
}

@Test func aWrongCapitalCountsAsAnEdit() {
    let score = ZeroEditScore(reference: "Please call me tomorrow.", heard: "please call me tomorrow.")
    #expect(score.edits == 1)
    #expect(!score.isZero)
    // Swapping one punctuation mark for another is a change the person can see.
    #expect(ZeroEditScore(reference: "Fine, thanks.", heard: "Fine. Thanks.").edits > 0)
}

@Test func onlyWhitespaceAroundTheTextIsForgiven() {
    #expect(ZeroEditScore(reference: "  Hello there.  ", heard: "Hello there.").isZero)
    // A run of spaces inside the text is invisible, so it is not an edit.
    #expect(ZeroEditScore(reference: "Hello  there.", heard: "Hello there.").isZero)
}

@Test func anEmptyTranscriptionIsAFailureThatStaysInTheCount() throws {
    let summary = try #require(
        RivalAccuracySummary([
            run("Hello there.", heard: "Hello there."),
            run("Call me at noon.", heard: "", failure: "no text within 10 s"),
        ]))
    #expect(summary.zeroEditClips == 1)
    #expect(summary.zeroEditRate == 0.5)
    // The clip that produced nothing is still one of the clips measured.
    #expect(summary.wordErrors.clips == 2)
    #expect(summary.wordErrors.rate > 0)
    // And an empty reading is never quietly counted as a perfect clip.
    #expect(ZeroEditScore(reference: "Hi.", heard: "   ").isEmpty)
    #expect(!ZeroEditScore(reference: "Hi.", heard: "   ").isZero)
}

@Test func capitalsCostZeroEditsButNotWordErrors() throws {
    let summary = try #require(RivalAccuracySummary([run("Hello there.", heard: "hello there.")]))
    #expect(summary.zeroEditRate == 0)
    #expect(summary.cleanWordShare == 1)
}

// MARK: - Latency

@Test func percentilesOnOneTwoAndTwentySamples() throws {
    // The nearest-rank percentile, so a p95 of two clips is the slower one and
    // a p95 of twenty is the nineteenth fastest.
    let cases: [(times: [Double], p50: Double, p95: Double)] = [
        ([250], 250, 250),
        ([100, 300], 100, 300),
        ((1...20).map(Double.init), 10, 19),
    ]
    for example in cases {
        let summary = try #require(RivalLatencySummary(times: example.times, failed: 0))
        #expect(summary.p50Ms == example.p50, "p50 of \(example.times.count) samples")
        #expect(summary.p95Ms == example.p95, "p95 of \(example.times.count) samples")
    }
}

@Test func aClipThatNeverShowedTextCountsAgainstTheTarget() throws {
    let summary = try #require(RivalLatencySummary(times: [100, 200], failed: 2))
    #expect(summary.shareUnderLimit == 0.5)
    // Nothing timed is no summary at all, rather than a perfect zero.
    #expect(RivalLatencySummary(times: [], failed: 3) == nil)
}

// MARK: - Memory

@Test func memoryIsAveragedOverTheTimeEachReadingStandsFor() throws {
    let summary = try #require(
        RivalMemorySummary([
            RivalMemorySample(atMs: 0, footprint: 100_000_000, processes: 2),
            RivalMemorySample(atMs: 10, footprint: 200_000_000, processes: 2),
            RivalMemorySample(atMs: 30, footprint: 120_000_000, processes: 2),
        ]))
    #expect(summary.samples == 3)
    #expect(summary.peakMB == 200)
    // 100 MB for 10 ms, 200 MB for 20 ms: 166.7 MB on average, not 140.
    #expect(abs(summary.averageMB - 500.0 / 3) < 0.001)
    #expect(summary.longestGapMs == 20)
    #expect(!summary.underLimit)
    #expect(RivalMemorySummary([]) == nil)
}

@Test func theOwnerLimitIsUnderTwoHundredMegabytes() throws {
    let below = try #require(RivalMemorySummary([RivalMemorySample(atMs: 0, footprint: 199_000_000, processes: 1)]))
    #expect(below.underLimit)
    let at = try #require(RivalMemorySummary([RivalMemorySample(atMs: 0, footprint: 200_000_000, processes: 1)]))
    #expect(!at.underLimit)
}

// MARK: - Clips

@Test func aClipWithoutReferenceTextIsRejectedWhenTheManifestLoads() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rival-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let manifest = folder.appendingPathComponent("manifest.json")

    try Data(#"{"clips":[{"id":"a","file":"a.wav","reference":"   "}]}"#.utf8).write(to: manifest)
    #expect(throws: BenchError.self) { try RivalManifest.load(from: manifest) }

    // A missing reference is refused too, not only an empty one.
    try Data(#"{"clips":[{"id":"a","file":"a.wav"}]}"#.utf8).write(to: manifest)
    #expect(throws: BenchError.self) { try RivalManifest.load(from: manifest) }

    // So is a manifest with nothing in it.
    try Data(#"{"clips":[]}"#.utf8).write(to: manifest)
    #expect(throws: BenchError.self) { try RivalManifest.load(from: manifest) }
}

@Test func aManifestWithEveryReferenceIsAccepted() throws {
    let clips = try RivalManifest.checked([RivalClip(id: "a", reference: "Hi there.", file: "a.wav", seconds: 1)])
    #expect(clips.count == 1)
    let folder = URL(fileURLWithPath: "/tmp/clips")
    #expect(RivalManifest.file(for: clips[0], in: folder).path == "/tmp/clips/a.wav")
}

// MARK: - What appeared in the field

@Test func theNewTextIsThePartThatWasNotThereBefore() {
    #expect(InsertedText.between(before: "", after: "Hello there.") == "Hello there.")
    #expect(InsertedText.between(before: "Hello there.", after: "Hello there. And you.") == " And you.")
    #expect(InsertedText.between(before: "abc", after: "abc") == "")
    // The app wrote at the cursor rather than at the end.
    #expect(
        InsertedText.between(before: "one two", after: "one three two").trimmingCharacters(in: .whitespaces) == "three")
    // The field was replaced rather than added to, so all of it is new.
    #expect(InsertedText.between(before: "old text", after: "brand new") == "brand new")
}

// MARK: - Hotkeys

@Test func hotkeysAreReadAsTheConfigWritesThem() throws {
    let fn = try RivalHotkey("fn")
    #expect(fn.key.virtualCode == 63)
    #expect(fn.flags & 0x80_0000 != 0)
    #expect(fn.heldKeys.isEmpty)
    #expect(fn.name == "fn")

    let chord = try RivalHotkey("cmd+shift+d")
    #expect(chord.key.virtualCode == 2)
    #expect(chord.flags & 0x10_0000 != 0)
    #expect(chord.flags & 0x2_0000 != 0)
    #expect(chord.heldKeys.map(\.virtualCode) == [55, 56])
    #expect(chord.name == "cmd+shift+d")

    let rightOption = try RivalHotkey("right-option")
    #expect(rightOption.key.virtualCode == 61)
    #expect(rightOption.key.isModifier)
    #expect(rightOption.name == "right-option")
}

@Test func hotkeysThatCouldNotWorkAreRefused() {
    #expect(throws: BenchError.self) { try RivalHotkey("banana") }
    #expect(throws: BenchError.self) { try RivalHotkey("") }
    // Only the last part may be an ordinary key.
    #expect(throws: BenchError.self) { try RivalHotkey("d+cmd") }
    // A modifier key cannot be the thing held while another key is pressed.
    #expect(throws: BenchError.self) { try RivalHotkey("cmd+shift") }
}

// MARK: - Config

@Test func theConfigFillsInWhatIsOptionalAndPicksTheApp() throws {
    let json = """
        {"apps":[{"id":"cadence","name":"Cadence","version":"1.0.2","bundleIdentifier":"io.github.koryei.cadence",
        "processing":"local","network":"home fibre","hotkey":"fn","style":"hold"}]}
        """
    let config = try JSONDecoder().decode(RivalConfig.self, from: Data(json.utf8))
    #expect(config.device == "BlackHole 2ch")
    #expect(config.timeoutSeconds == 10)
    #expect(config.settleSeconds == 1)
    #expect(try config.app(named: nil).id == "cadence")
    #expect(try config.app(named: "Cadence").id == "cadence")
}

@Test func aConfigThatCannotProduceAnHonestResultIsRefused() throws {
    // A network is part of the result, not decoration.
    #expect(throws: BenchError.self) { try RivalConfig(apps: [try app(network: " ")]).checked() }
    #expect(throws: BenchError.self) { try RivalConfig(apps: [try app(version: "")]).checked() }
    #expect(throws: BenchError.self) { try RivalConfig(apps: []).checked() }
    #expect(throws: BenchError.self) { try RivalConfig(apps: [try app(), try app()]).checked() }
    // Two apps in one config means the command line has to say which.
    #expect(throws: BenchError.self) { try RivalConfig(apps: [try app(id: "a"), try app(id: "b")]).app(named: nil) }
    #expect(throws: BenchError.self) { try RivalConfig(apps: [try app()]).app(named: "wispr") }
}

// MARK: - Settings and the plan

/// A clips folder with one clip and a config beside it, for the plan tests.
private struct Fixture {
    let folder: URL

    var config: URL { folder.appendingPathComponent("rivals.json") }

    func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}

private func makeFixture(apps: [RivalAppSettings]) throws -> Fixture {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rival-plan-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data().write(to: folder.appendingPathComponent("clip.wav"))
    let manifest = #"{"clips":[{"id":"a","file":"clip.wav","reference":"Hi there.","seconds":2}]}"#
    try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))
    try JSONEncoder().encode(RivalConfig(apps: apps)).write(to: folder.appendingPathComponent("rivals.json"))
    return Fixture(folder: folder)
}

@Test func thePlanOnlyNamesWhatWouldHappen() throws {
    let fixture = try makeFixture(apps: [try app()])
    defer { fixture.cleanUp() }
    let settings = try RivalSettings(arguments: [
        "--config", fixture.config.path, "--clips", fixture.folder.path, "--plan",
    ])
    #expect(settings.onlyPlan)

    let plan = try RivalPlan(settings: settings)
    #expect(plan.clips?.count == 1)
    #expect(plan.lines().contains { $0.contains("BlackHole 2ch") })
    #expect(plan.lines().contains { $0.contains("hotkey: fn (hold)") })
    let app = try #require(plan.apps.first)
    // Two seconds of sound, plus a moment to press and see the text.
    let minutes = try #require(plan.estimatedMinutes(for: app))
    #expect(minutes > 0 && minutes < 1)
    #expect(try plan.runPlan().clips.count == 1)
}

@Test func aPlanCoversEveryAppWhileARunMeasuresOne() throws {
    let fixture = try makeFixture(apps: [try app(id: "a", name: "A"), try app(id: "b", name: "B")])
    defer { fixture.cleanUp() }
    let folder = fixture.folder.path
    let config = fixture.config.path

    let plan = try RivalPlan(
        settings: try RivalSettings(arguments: ["--config", config, "--clips", folder, "--plan"]))
    #expect(plan.apps.map(\.id) == ["a", "b"])
    #expect(throws: BenchError.self) { try plan.runPlan() }

    // A run has to say which app, because each needs its own text field ready.
    #expect(throws: BenchError.self) {
        try RivalPlan(settings: try RivalSettings(arguments: ["--config", config, "--clips", folder]))
    }
    let chosen = try RivalPlan(
        settings: try RivalSettings(arguments: ["--config", config, "--clips", folder, "--app", "b"]))
    #expect(chosen.apps.map(\.id) == ["b"])
}

@Test func aMissingSoundFileStopsARunButNotAPlan() throws {
    let fixture = try makeFixture(apps: [try app()])
    defer { fixture.cleanUp() }
    try FileManager.default.removeItem(at: fixture.folder.appendingPathComponent("clip.wav"))
    let settings = try RivalSettings(arguments: [
        "--config", fixture.config.path, "--clips", fixture.folder.path, "--plan",
    ])
    let plan = try RivalPlan(settings: settings)
    #expect(plan.clips == nil)
    #expect(plan.lines().contains { $0.contains("MISSING") })
    #expect(throws: BenchError.self) { try plan.runPlan() }
}

@Test func theCommandLineRefusesWhatItCannotUse() throws {
    #expect(try RivalSettings(arguments: ["--help"]).help)
    #expect(try RivalSettings(arguments: ["--plan"]).onlyPlan)
    #expect(throws: BenchError.self) { try RivalSettings(arguments: ["--config"]) }
    #expect(throws: BenchError.self) { try RivalSettings(arguments: ["--nonsense", "x"]) }
    #expect(throws: BenchError.self) { try RivalSettings(arguments: []) }
}

// MARK: - Results and the report

@Test func theReportNamesTheAppTheMacTheNetworkAndEveryFailedClip() throws {
    var results = RivalResults(surroundings: try surroundings())
    results.busySeconds = 61
    results.add(run("Hello there.", heard: "Hello there.", ms: 200, clip: "hello"))
    results.add(
        run("Call me at noon.", heard: "", ms: nil, failure: "no text within 10 s", clip: "call"))

    let markdown = RivalReport(results: results).markdown()
    #expect(markdown.contains("Cadence 1.0.2"))
    #expect(markdown.contains("Mac14,5"))
    #expect(markdown.contains("macOS 15.3.1"))
    #expect(markdown.contains("home fibre, 200 Mbit/s, Berlin"))
    #expect(markdown.contains("BlackHole 2ch"))
    #expect(markdown.contains("no text within 10 s"))
    #expect(markdown.contains("50.00%"))
    #expect(markdown.contains("1.0 minutes"))

    // The JSON is enough to recompute the tables.
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let decoded = try decoder.decode(RivalResults.self, from: results.json())
    #expect(decoded.runs.count == 2)
    #expect(decoded.runs[1].outcome == .failed)
    #expect(decoded.surroundings.app.network == "home fibre, 200 Mbit/s, Berlin")
}

@Test func theExampleConfigIsOneThatCanBeCopied() throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../rivals.example.json").standardized
    let config = try RivalConfig.load(from: file)
    #expect(config.device == "BlackHole 2ch")
    #expect(config.apps.contains { $0.id == "cadence" })
    // Every entry has to be measurable, so the placeholders must still be filled.
    #expect(config.apps.allSatisfy { $0.processing == .local || $0.processing == .cloud })
}
