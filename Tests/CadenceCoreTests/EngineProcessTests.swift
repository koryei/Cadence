import Foundation
import Testing

@testable import CadenceCore

/// A tiny engine that speaks the contract in PLAN.md. The "model" name chooses
/// how it behaves.
enum FakeEngineScript {
    static let url: URL = {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cadence-fake-engine-\(UUID().uuidString).sh")
        let script = #"""
            #!/bin/sh
            [ "$1" = session ] || exit 2
            mode=$(basename "$2")
            [ "$mode" = dies-loading ] && exit 1
            if [ "$mode" = chatty ]; then
              # Far more than a pipe holds, on both outputs.
              head -c 300000 /dev/zero | tr '\0' 'x' >&2
              i=0; while [ $i -lt 3000 ]; do
                echo '{"event":"progress","note":"a message this version does not know about"}'
                i=$((i+1)); done
            fi
            echo '{"event":"ready","version":"9.9"}'
            warmed=0
            while read -r verb id path; do
              [ "$verb" = abandon ] && continue  # Too late, or nothing to abandon.
              [ "$verb" = warm ] && { warmed=$((warmed+1)); continue; }
              case "$mode" in
                crashes) exit 1 ;;
                hangs) exec sleep 600 ;;
                counts)
                  # Answers only the second request, and then both.
                  if [ "$id" = 2 ]; then for each in 1 2; do
                    echo "{\"event\":\"result\",\"id\":$each,\"text\":\"$warmed\",\"no_speech\":0,\"hit_limit\":false}"
                  done; fi ;;
                drafts)
                  # Like the real one: the next line, whatever it is, ends the draft.
                  [ "$verb" = draft ] || exit 1
                  read -r verb rest
                  [ "$verb" = abandon ] || exit 1
                  echo "{\"event\":\"error\",\"id\":$id,\"message\":\"abandoned\"}" ;;
                garbage) echo 'Segmentation fault' ;;
                reports) echo "{\"event\":\"error\",\"id\":$id,\"message\":\"bad file\"}" ;;
                reversed)
                  if [ "$id" = 1 ]; then first=$path; else
                    echo "{\"event\":\"result\",\"id\":$id,\"text\":\"$path\",\"no_speech\":0,\"hit_limit\":false}"
                    echo "{\"event\":\"result\",\"id\":1,\"text\":\"$first\",\"no_speech\":0,\"hit_limit\":false}"
                  fi ;;
                *) echo "{\"event\":\"result\",\"id\":$id,\"text\":\"$path\",\"no_speech\":0.02,\"hit_limit\":true,\"new\":[1]}" ;;
              esac
            done
            """#
        try! Data(script.utf8).write(to: url)
        try! FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }()
}

@Suite(.timeLimit(.minutes(1)))
struct EngineProcessTests {
    let clock = ManualClock()
    let recording = URL(fileURLWithPath: "/tmp/Application Support/a.wav")

    private func engine(_ mode: String) throws -> EngineProcess {
        try EngineProcess(
            executable: FakeEngineScript.url, model: URL(fileURLWithPath: "/models/\(mode)"),
            clock: clock)
    }

    private func transcribe(_ engine: EngineProcess) async throws -> Transcript {
        try await engine.transcribe(recording, timeout: .seconds(10))
    }

    /// Waits for the process to be gone, not merely told to stop.
    private func expectGone(_ process: Int32) async throws {
        for _ in 0..<500 {
            if kill(process, 0) != 0 { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The engine process was left behind")
    }

    @Test func returnsTheResultForAPathWithSpaces() async throws {
        let result = try await transcribe(engine("normal"))
        #expect(
            result == Transcript(text: recording.path, noSpeechProbability: 0.02, hitLimit: true))
    }

    @Test func answersInTheWrongOrderReachTheRightRequest() async throws {
        let engine = try engine("reversed")
        try await engine.waitUntilReady()
        async let a = engine.transcribe(URL(fileURLWithPath: "/a.wav"), timeout: .seconds(10))
        async let b = engine.transcribe(URL(fileURLWithPath: "/b.wav"), timeout: .seconds(10))
        let texts = try await [a.text, b.text]
        #expect(texts == ["/a.wav", "/b.wav"])
    }

    @Test func outputLargerThanAPipeDoesNotFreezeTheEngine() async throws {
        #expect(try await transcribe(engine("chatty")).text == recording.path)
    }

    @Test(arguments: [
        ("dies-loading", EngineError.exited), ("crashes", .exited), ("garbage", .badOutput),
        ("reports", .reported("bad file")),
    ])
    func failuresAreReported(mode: String, error: EngineError) async throws {
        let engine = try engine(mode)
        await #expect(throws: error) { try await transcribe(engine) }
    }

    @Test func anAbandonedDraftFailsAndTheEngineGoesOn() async throws {
        let engine = try engine("drafts")
        try await engine.waitUntilReady()
        for _ in 1...2 {
            let draft = Task { try await engine.draft(recording, timeout: .seconds(10)) }
            await clock.waitForSleeper()
            // Ignored until the request is on its way, so ask until it has an effect.
            let asking = Task {
                while !Task.isCancelled { engine.abandonDraft(); try await Task.sleep(for: .milliseconds(20)) }
            }
            await #expect(throws: EngineError.reported("abandoned")) { try await draft.value }
            asking.cancel()
            _ = await asking.result
        }
    }

    /// A warm request must never stand between the person and their words, or end a draft.
    @Test func onlyAnIdleEngineIsKeptWarm() async throws {
        let engine = try engine("counts")
        try await engine.waitUntilReady()
        engine.keepWarm()
        let first = Task { try await engine.draft(recording, timeout: .seconds(10)) }
        await clock.waitForSleeper()
        // The request is registered just after its time limit starts.
        try await Task.sleep(for: .milliseconds(100))
        engine.keepWarm()
        #expect(try await transcribe(engine).text == "1")
        _ = try await first.value
    }

    @Test func stuckEngineTimesOutAndIsRemoved() async throws {
        let engine = try engine("hangs")
        try await engine.waitUntilReady()
        let result = Task { try await transcribe(engine) }
        await clock.waitForSleeper()
        clock.advance(by: .seconds(11))
        await #expect(throws: EngineError.timedOut) { try await result.value }
        try await expectGone(engine.processIdentifier)
    }

    @Test func forgettingAnEngineDoesNotLeaveItsProcessBehind() async throws {
        var engine: EngineProcess? = try engine("normal")
        try await engine?.waitUntilReady()
        let process = try #require(engine?.processIdentifier)
        engine = nil
        try await expectGone(process)
    }

    @Test func pathThatWouldBecomeTwoCommandsIsRefused() async throws {
        let engine = try engine("normal")
        await #expect(throws: EngineError.unsupportedPath) {
            try await engine.transcribe(
                URL(fileURLWithPath: "/a\ntranscribe 2 /b"), timeout: .seconds(1))
        }
    }

    @Test func missingEngineIsAnErrorAndNotACrash() {
        #expect(throws: (any Error).self) {
            try EngineProcess(
                executable: URL(fileURLWithPath: "/no/such/engine"), model: recording, clock: clock)
        }
    }
}
