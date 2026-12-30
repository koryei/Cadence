import AppKit
import BenchCore

/// The raw results file: enough to recompute every table.
struct Results: Codable {
    let startedAt: Date
    let machine: Machine
    let textDestination: String
    let limitMs: Double
    let seed: UInt64
    let rounds: Int
    let busySeconds: Double
    let conditions: [Conditions]
    let runs: [RunRecord]
}

/// Uses another program's text field only if macOS already trusts this
/// program. It never asks for the permission.
@MainActor
func chooseDestination() throws -> any TextDestination {
    guard AXIsProcessTrusted() else { return OwnWindowDestination() }
    let here = URL(filePath: CommandLine.arguments[0]).deletingLastPathComponent()
    return try AccessibilityDestination(targetProgram: here.appending(path: "InsertTarget"))
}

@MainActor
func run() throws {
    let settings = try Settings(arguments: Array(CommandLine.arguments.dropFirst()))
    let clips = try ClipManifest.load(from: settings.manifest)
    guard !clips.isEmpty else { throw BenchError("the manifest lists no clips") }
    let destination = try chooseDestination()
    print("Inserting into \(destination.summary)")

    let workFolder = FileManager.default.temporaryDirectory.appending(path: "cadence-bench-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: workFolder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: workFolder) }

    let startedAt = Date()
    let watch = Stopwatch()
    let benchmark = try Benchmark(settings: settings, clips: clips, destination: destination, workFolder: workFolder)
    try benchmark.runAll()
    let busySeconds = watch.totalMs() / 1000

    let results = Results(
        startedAt: startedAt, machine: .current(), textDestination: destination.summary, limitMs: settings.limitMs,
        seed: settings.seed, rounds: settings.rounds, busySeconds: busySeconds,
        conditions: benchmark.conditions, runs: benchmark.runs)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(results).write(to: URL(filePath: settings.output + ".json"))

    let report = Report(runs: benchmark.runs, clips: clips, limitMs: settings.limitMs).markdown(
        machine: results.machine, conditions: results.conditions, destination: destination.summary,
        busySeconds: busySeconds)
    try Data(report.utf8).write(to: URL(filePath: settings.output + ".md"))
    print(report)
}

// AppKit is needed for text fields; this program itself shows no window.
NSApplication.shared.setActivationPolicy(.prohibited)
do {
    try run()
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
