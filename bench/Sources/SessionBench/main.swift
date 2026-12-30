import BenchCore
import CadenceCleanup
import CadenceCore
import Foundation

struct Run: Codable {
    let clip: String
    let targetSeconds: Double
    let round: Int
    let text: String
    let releaseToInsertedMs: Double?
    let usedDraft: Bool
    let timings: StageTimings?
}

struct Report: Codable {
    let machine: Machine
    let model: String
    let conditions: [Conditions]
    let runs: [Run]
}

struct Problem: Error, CustomStringConvertible {
    let description: String
}

/// Reads options such as "--rounds 3".
func option(_ name: String) throws -> String {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: "--\(name)"), index + 1 < arguments.count else {
        throw Problem(description: "missing --\(name)")
    }
    return arguments[index + 1]
}

/// The sound of a clip. The test clips are always 16 kHz, 16-bit and mono.
func samples(of url: URL) throws -> [Int16] {
    let file = try Data(contentsOf: url)
    guard let marker = file.range(of: Data("data".utf8)) else {
        throw Problem(description: "\(url.lastPathComponent) is not a WAV file")
    }
    let sound = file.dropFirst(marker.upperBound + 4)
    return stride(from: sound.startIndex, to: sound.endIndex - 1, by: 2).map {
        Int16(bitPattern: UInt16(sound[$0]) | UInt16(sound[$0 + 1]) << 8)
    }
}

func waitUntilFinished(_ session: DictationSession) async {
    for await state in session.states where state.isFinal { return }
}

func milliseconds(_ value: Double?) -> String {
    value.map { String(format: "%.0f", $0) } ?? "failed"
}

func printSummary(_ name: String, _ runs: [Run]) {
    let times = runs.compactMap(\.releaseToInsertedMs)
    guard let summary = Statistics.summarise(times, failures: runs.count - times.count, limitMs: 500)
    else { return print("\(name): every run failed") }
    let drafts = runs.count { $0.usedDraft }
    print(
        "\(name): median \(milliseconds(summary.medianMs)), p95 \(milliseconds(summary.p95Ms)),",
        "max \(milliseconds(summary.maxMs)) ms,",
        String(format: "%.1f%% under 500 ms,", summary.shareUnderLimit * 100),
        "\(drafts) of \(runs.count) used a draft")
}

let engine = URL(fileURLWithPath: try option("engine"))
let model = URL(fileURLWithPath: try option("model"))
let clipFolder = URL(fileURLWithPath: try option("clips"))
let clips = try ClipManifest.load(from: URL(fileURLWithPath: option("manifest")))
let output = URL(fileURLWithPath: try option("output"))
guard let rounds = Int(try option("rounds")), rounds > 0 else {
    throw Problem(description: "--rounds needs a number above 0")
}

let historyFolder = FileManager.default.temporaryDirectory
    .appendingPathComponent("cadence-session-bench-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: historyFolder) }

let microphone = ClipMicrophone()
let clock = SystemClock()
let history = try HistoryStore(directory: historyFolder, clock: clock)
let session = DictationSession(
    .init(
        microphone: microphone, inserter: AcceptingInserter(), history: history, clock: clock,
        startEngine: { try EngineProcess(executable: engine, model: model, clock: clock) },
        cleanUp: TranscriptCleaner.clean))

var generator = SeededGenerator(seed: 1)
var runs: [Run] = []
var conditions = [Conditions.now("before")]

for round in 1...rounds {
    for clip in clips.shuffled(using: &generator) {
        let sound = try samples(of: clipFolder.appendingPathComponent("\(clip.id).wav"))
        microphone.load(sound) { session.release() }
        session.press()
        await waitUntilFinished(session)

        // A dictation that failed is counted, never skipped.
        let entry = await history.entries().first
        let time = entry?.outcome == .inserted ? entry?.timings.releaseToInserted : nil
        runs.append(
            Run(
                clip: clip.id, targetSeconds: clip.targetSeconds, round: round,
                text: entry?.originalText ?? "", releaseToInsertedMs: time.map { $0 * 1000 },
                usedDraft: entry?.timings.usedDraft ?? false, timings: entry?.timings))
        print("round \(round), \(clip.targetSeconds) s:", milliseconds(runs.last?.releaseToInsertedMs), "ms")
        if let entry { try await history.delete(entry.id) }
        try await Task.sleep(for: .seconds(1))
    }
    conditions.append(.now("after round \(round)"))
}

print()
printSummary("All clips", runs)
for (length, group) in Dictionary(grouping: runs, by: \.targetSeconds).sorted(by: { $0.key < $1.key }) {
    printSummary("\(length) s", group)
}
printSummary("With a draft", runs.filter(\.usedDraft))
printSummary("Without a draft", runs.filter { !$0.usedDraft })

let transcripts = Dictionary(uniqueKeysWithValues: clips.map { ($0.id, $0.transcript) })
let errors = runs.map { WordErrorRate.compare(reference: transcripts[$0.clip] ?? "", hypothesis: $0.text) }
let edits = errors.reduce(0) { $0 + $1.edits }
let words = errors.reduce(0) { $0 + $1.referenceWords }
print(String(format: "Word error rate: %.2f%% (%d of %d words)", 100 * Double(edits) / Double(words), edits, words))

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try encoder.encode(
    Report(machine: .current(), model: model.lastPathComponent, conditions: conditions, runs: runs)
).write(to: output)
