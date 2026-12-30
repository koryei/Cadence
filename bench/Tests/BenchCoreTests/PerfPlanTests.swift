import Foundation
import Testing
@testable import BenchCore

/// This test file, as a file that certainly exists.
private let someFile = #filePath
private let manifests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../clips").standardized.path

private func settings(_ arguments: String...) throws -> PerfSettings {
    try PerfSettings(
        arguments: arguments + ["--manifests", manifests], defaultWorker: URL(fileURLWithPath: someFile))
}

@Test func filesWithoutANameAreSharedByBothSides() throws {
    let settings = try settings(
        "quick", "--engine", "A=\(someFile)", "--engine", "B=\(manifests)/speed.json", "--model", someFile)
    #expect(settings.sides.map(\.label) == ["A", "B"])
    #expect(settings.sides[0].engine != settings.sides[1].engine)
    #expect(settings.sides[0].model == settings.sides[1].model)
}

@Test func unclearRequestsAreRefusedInsteadOfGuessed() {
    #expect(throws: BenchError.self) { try settings("quick", "--model", someFile) }
    #expect(throws: BenchError.self) { try settings("quick", "--engine", "A=\(someFile)", "--model", someFile) }
    #expect(throws: BenchError.self) { try settings("quick", "--engine", "/no/such/file", "--model", someFile) }
    #expect(throws: BenchError.self) { try settings("full", "--engine", someFile, "--model", someFile, "--sets", "loud") }
}

@Test func theQuickRunTakesAboutThreeMinutesAndNeverUsesHeldOutClips() throws {
    let plan = try PerfPlan(settings("quick", "--engine", "A=\(someFile)", "--engine", "B=\(someFile)", "--model", someFile))
    #expect(plan.estimatedMinutes().reduce(0) { $0 + $1.minutes } < 3.6)
    #expect(plan.accuracy.allSatisfy { $0.split == .tune })
    #expect(Set(plan.accuracy.map(\.speaker)).count == 36)
}

/// Guards the promises made about the clips, whatever later changes the lists.
@Test func theManifestsHoldWhatTheReadmePromises() throws {
    let plan = try PerfPlan(settings("full", "--engine", someFile, "--model", someFile))
    for (group, least) in [("1.5 s", 12), ("5 s", 12), ("15 s", 12), ("20 s", 12)] {
        let clips = plan.speed.filter { $0.group == group }.map(\.clip)
        #expect(clips.count >= least)
        #expect(Set(clips.map(\.speaker)).count == clips.count, "\(group) repeats a speaker")
    }
    #expect(plan.burstRows.joined().allSatisfy { $0.clip.transcript.split(separator: " ").count == 4 })

    let all = try AccuracyClip.load(from: URL(fileURLWithPath: manifests + "/accuracy.json"))
    let halves = Dictionary(grouping: all, by: \.split)
    #expect(all.count >= 500 && halves[.tune]?.count == halves[.heldOut]?.count)
    #expect(all.reduce(0) { $0 + $1.transcript.split(separator: " ").count } >= 8000)
    let voices = halves.mapValues { Set($0.map(\.speaker)) }
    #expect(voices[.tune]?.isDisjoint(with: voices[.heldOut] ?? []) == true)
}

@Test func neitherSideAlwaysGoesFirst() {
    let first = (1...2).flatMap { round in (0..<6).map { Turns.order(["A", "B"], item: $0, round: round)[0] } }
    #expect(first.count { $0 == "A" } == 6)
    // The same clip starts with the other side in the next round.
    #expect(zip(first[..<6], first[6...]).allSatisfy { $0 != $1 })
}

private func trace(_ clip: String, heard: String?) -> DictationTrace {
    var trace = DictationTrace(clip: clip)
    trace.heardText = heard
    trace.visibleAt = heard == nil ? nil : 1
    return trace
}

@Test func burstsThatAreLostOrSwappedAreFound() {
    let transcripts = ["1": "HE HAD THREE SHIPS", "2": "A PLAIN BLACK GOWN", "3": "SHALL WE BE COMRADES"]
    let good = BurstCheck([trace("1", heard: "He had three ships."), trace("2", heard: "A plane black gown.")], transcripts: transcripts)
    #expect(good.isClean)
    let bad = BurstCheck([trace("1", heard: "A plain black gown."), trace("2", heard: nil), trace("3", heard: "Shall we be comrades?")], transcripts: transcripts)
    #expect(bad.mixedUp == [0] && bad.dropped == [1])
}

@Test func timeAfterTheEngineStartsAtTheReleaseIfADraftWasReady() {
    var trace = DictationTrace(clip: "1")
    trace.pressedAt = 0
    trace.releasedAt = 5_000_000
    trace.visibleAt = 9_000_000
    trace.engineCalls = [.init(startedAt: 1_000_000, endedAt: 2_000_000)]
    #expect(StageTimes(trace).engineFinishedToVisible == 4)
    trace.engineCalls.append(.init(startedAt: 5_000_000, endedAt: 8_000_000))
    #expect(StageTimes(trace).engineFinishedToVisible == 1)
    #expect(StageTimes(trace).releaseToVisible == 4)
}
