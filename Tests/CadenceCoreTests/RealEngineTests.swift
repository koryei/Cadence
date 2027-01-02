import Foundation
import Testing

@testable import CadenceCore

/// Dictates to the real engine and the real model, which only the "Test app" workflow
/// has. `CADENCE_REAL_ENGINE` names a folder with `engine`, `model.bin` and `speech.wav`,
/// President Kennedy's "ask not what your country can do for you".
///
/// Everything else tests what Cadence does with the answers. This tests that the answers
/// are what we think they are.
private let files = ProcessInfo.processInfo.environment["CADENCE_REAL_ENGINE"]
    .map { URL(fileURLWithPath: $0) }

@Suite(.enabled(if: files != nil), .serialized, .timeLimit(.minutes(10)))
struct RealEngineTests {
    private func dictate(_ sound: [Int16], with weights: PreparedWeights) async throws
        -> (result: DictationState, text: String)
    {
        let rig = try Rig(startEngine: { try weights.startEngine() })
        await rig.press()
        rig.microphone.hear(sound)
        rig.session.release()
        return (await rig.result(), rig.inserted.joined())
    }

    @Test func wordsArriveAndSilenceStaysSilent() async throws {
        let files = try #require(files)
        let model = files.appendingPathComponent("model.bin")
        let weights = PreparedWeights(
            executable: files.appendingPathComponent("engine"), model: model, clock: SystemClock())
        await weights.prepare()
        #expect(FileManager.default.fileExists(atPath: PreparedWeights.file(for: model).path))

        let wav = try Data(contentsOf: files.appendingPathComponent("speech.wav")).dropFirst(44)
        let words = [Int16](unsafeUninitializedCapacity: wav.count / 2) { buffer, count in
            count = wav.copyBytes(to: buffer) / 2
        }
        let loud = try await dictate(words, with: weights)
        #expect(loud.result == .inserted)
        #expect(loud.text.contains("what your country can do for you"))

        // The same words at a hundredth of the loudness, in a room that can be heard.
        let quiet = zip(words, room(Double(words.count) / 16_000)).map { $0 / 100 + $1 }
        let faint = try await dictate(quiet, with: weights)
        print("Quiet voice: \(faint)")
        #expect(faint.result == .inserted)
        #expect(faint.text.contains("country"))

        // The key clicks, and then nobody says anything.
        for level in [-65.0, -55, -45] {
            let nobody = speech(0.04) + noise(3, level: level)
            let silence = try await dictate(nobody, with: weights)
            #expect(silence.result == .savedToHistoryOnly(.noWords))
            #expect(silence.text == "")
        }
    }

    /// The same speech in one piece and clause by clause. Every word must come once, and
    /// the sound must really have been cut, or this would prove nothing.
    @Test func clausesGiveTheSameWordsAsTheWholeRecording() async throws {
        let files = try #require(files)
        let weights = PreparedWeights(
            executable: files.appendingPathComponent("engine"),
            // The name tells the app which model it is, and so whether it may join clauses.
            model: files.appendingPathComponent("ggml-large-v3-turbo-q8_0.bin"), clock: SystemClock())
        await weights.prepare()
        let wav = try Data(contentsOf: files.appendingPathComponent("speech.wav")).dropFirst(44)
        let words = [Int16](unsafeUninitializedCapacity: wav.count / 2) { buffer, count in
            count = wav.copyBytes(to: buffer) / 2
        }
        let rig = try Rig(
            startEngine: { try weights.startEngine() },
            clauseRules: ClauseRules(mayEnd: { !$0.isEmpty }, join: { $0 + " " + $1 }))
        await rig.press()
        for _ in 1...2 {
            rig.microphone.hear(words + room(0.6))
            // A file appears while a clause is transcribed, and goes when it is done.
            while rig.folder.files("draft").isEmpty { await Task.yield() }
            while !rig.folder.files("draft").isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        }
        rig.microphone.hear(words)
        rig.session.release()
        #expect(await rig.result() == .inserted)
        let text = rig.inserted.joined()
        print("Clause by clause: \(text)")
        #expect(text.components(separatedBy: "what your country can do for you").count == 4)
        #expect(text.components(separatedBy: "what you can do for your country").count == 4)
        #expect(try #require(await rig.history.entries().first).timings.clauses ?? 0 > 1)
    }
}
