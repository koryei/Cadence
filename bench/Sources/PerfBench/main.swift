import BenchCore
import Foundation

/// Appears at once, unlike `print`, also when the output goes to a file.
func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }

func printPlan(_ settings: PerfSettings, _ plan: PerfPlan) {
    let minutes = plan.estimatedMinutes()
    say("\(settings.mode.rawValue) run, sides: \(settings.sides.map(\.label).joined(separator: " and "))")
    for (part, time) in minutes { say("  \(part.rawValue): about \(String(format: "%.1f", time)) min") }
    say("  together: about \(String(format: "%.1f", minutes.reduce(0) { $0 + $1.minutes })) min")
}

func startPressure(_ settings: PerfSettings, program: URL) throws -> Helper? {
    guard let gigabytes = settings.pressureGB else { return nil }
    try PressureLimit.check(gigabytes, physicalGB: Int(ProcessInfo.processInfo.physicalMemory >> 30))
    let hog = try Helper(program, ["\(gigabytes)"])
    guard let line = hog.nextLine(within: 120) else { throw BenchError("the pressure helper did not start") }
    say("Memory helper: \(String(decoding: line, as: UTF8.self))")
    return hog
}

func run() throws {
    let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    let settings = try PerfSettings(
        arguments: Array(CommandLine.arguments.dropFirst()), defaultWorker: here.appendingPathComponent("AppWorker"))
    let plan = try PerfPlan(settings)
    printPlan(settings, plan)
    if settings.onlyPlan { return }
    if let missing = plan.missingFile() {
        throw BenchError("\(missing.path) is missing. Run bench/scripts/setup_perf.sh first")
    }

    let startedAt = Date()
    let results = Results(
        startedAt: startedAt, machine: .current(), mode: settings.mode, split: settings.split, route: settings.route,
        pressureGB: settings.pressureGB, seed: settings.seed,
        sides: try settings.sides.map {
            SideFiles(
                label: $0.label, engineSHA256: try FileDigest.sha256($0.engine),
                workerSHA256: try FileDigest.sha256($0.worker), modelSHA256: try FileDigest.sha256($0.model))
        })
    let hog = try startPressure(settings, program: here.appendingPathComponent("MemoryHog"))
    defer { hog?.stop() }
    let target = settings.route.needsOtherProgram
        ? try InsertTarget(here.appendingPathComponent("InsertTarget"), refusesAccessibility: settings.route == .paste)
        : nil

    say("Preparing the models, as the app does")
    let models = try PreparedModels(settings.sides)
    defer { models.remove() }
    let benchmark = try Benchmark(
        settings: settings, sides: models.sides, plan: plan, target: target, results: results)
    benchmark.runAll()

    let stamp = startedAt.formatted(.iso8601.timeSeparator(.omitted))
    let prefix = settings.output ?? "bench/results/perf-\(stamp)"
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(benchmark.results).write(to: URL(fileURLWithPath: prefix + ".json"))
    let report = Report(results: benchmark.results).markdown()
    try Data(report.utf8).write(to: URL(fileURLWithPath: prefix + ".md"))
    say("\n\(report)\nSaved \(prefix).json and .md")
    if let reason = benchmark.results.stoppedEarly { throw BenchError(reason) }
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
