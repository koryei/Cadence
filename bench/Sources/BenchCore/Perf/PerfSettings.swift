import Foundation

/// What is measured. A comparison has two sides that differ in their engine,
/// their model or the build of Cadence's own code.
public struct Side: Sendable {
    public let label: String
    public let engine, worker, model: URL
    /// Whether clauses are transcribed at pauses and joined, as in the app.
    public let joinsClauses: Bool

    public init(label: String, engine: URL, worker: URL, model: URL, joinsClauses: Bool = false) {
        self.label = label
        self.engine = engine
        self.worker = worker
        self.model = model
        self.joinsClauses = joinsClauses
    }
}

/// PerfBench's command-line options, checked once at the start.
public struct PerfSettings: Sendable {
    public enum Mode: String, Codable, Sendable { case quick, full }
    public enum Part: String, Codable, Sendable, CaseIterable { case resampling, cold, speed, bursts, accuracy }
    public enum Route: String, Codable, Sendable {
        /// The benchmark's own text field. Needs no permission.
        case own
        /// Another program's text field, through Accessibility.
        case accessibility
        /// A text field that refuses Accessibility, so Cadence pastes.
        case paste
        /// Nowhere, as in `SessionBench`.
        case none

        /// These use the keyboard focus and Cadence's own insertion code.
        public var needsOtherProgram: Bool { self == .accessibility || self == .paste }
    }

    public static let usage = """
        usage: PerfBench quick|full --engine PATH --model PATH [options]

        Compare two versions by naming them. Whatever has no name is shared:
          --engine A=PATH --engine B=PATH    two engines
          --model A=PATH --model B=PATH      two speech models
          --worker A=PATH --worker B=PATH    two builds of Cadence's code (scripts/build_worker.sh)
          --clauses A=off --clauses B=on     everything in one piece, or clause by clause as in the app

        Options:
          --parts LIST        any of resampling,cold,speed,bursts,accuracy (default: all but cold; full: all)
          --rounds N          times each speed clip is played (default 1; full: 2)
          --lengths LIST      any of 1.5,5,15,20,paused,classic; paused is two sentences with a pause
                              between them, classic the original 24 clips (default all but classic)
          --gaps LIST         milliseconds between bursts (default 100; full: 0,100,300)
          --cold N            first runs per side (default 2; full: 4)
          --sets LIST         any of clean,paused,noise10,noise5,quiet12,quiet20 (default clean; full: all)
          --split NAME        tune or held-out (default tune; full: held-out)
          --insert ROUTE      own, accessibility, paste or none (default own)
          --settle SECONDS    quiet time before each timed dictation (default 1)
          --pressure GB       take this much memory away during the run
          --seed N            changes the order of the clips (default 1)
          --clips FOLDER      default vendor/perf-clips
          --classic FOLDER    default vendor/bench-clips
          --manifests FOLDER  default bench/clips
          --output PREFIX     where the .json and .md go (default bench/results/perf-DATE)
          --plan              only show what would run and how long it takes
        """

    public private(set) var mode = Mode.quick
    public private(set) var sides: [Side] = []
    public private(set) var parts: Set<Part> = [.resampling, .speed, .bursts, .accuracy]
    public private(set) var rounds = 1
    public private(set) var lengths = ["1.5", "5", "15", "20", "paused"]
    public private(set) var gapsMs = [100.0]
    public private(set) var coldRuns = 2
    public private(set) var sets = [AccuracySet.clean]
    public private(set) var split = AccuracyClip.Split.tune
    public private(set) var route = Route.own
    public private(set) var pressureGB: Int?
    public private(set) var settleSeconds = 1.0
    public private(set) var seed: UInt64 = 1
    public private(set) var clips = URL(fileURLWithPath: "vendor/perf-clips")
    public private(set) var classicClips = URL(fileURLWithPath: "vendor/bench-clips")
    public private(set) var manifests = URL(fileURLWithPath: "bench/clips")
    public private(set) var output: String?
    public private(set) var onlyPlan = false

    /// - Parameter defaultWorker: the worker built together with PerfBench.
    public init(arguments: [String], defaultWorker: URL) throws {
        guard let mode = arguments.first.flatMap(Mode.init) else { throw BenchError(Self.usage) }
        self.mode = mode
        if mode == .full {
            parts = Set(Part.allCases)
            rounds = 2
            gapsMs = [0, 100, 300]
            coldRuns = 4
            sets = AccuracySet.allCases
            split = .heldOut
        }
        // Files by side. The empty name stands for every side.
        var engines: [String: URL] = [:], models: [String: URL] = [:], workers = ["": defaultWorker]
        var clauses: [String: Bool] = [:]

        var remaining = arguments.dropFirst()
        while let option = remaining.popFirst() {
            if option == "--plan" { onlyPlan = true; continue }
            guard let value = remaining.popFirst() else { throw BenchError("\(option) needs a value") }
            switch option {
            case "--engine": try Self.add(value, to: &engines)
            case "--model": try Self.add(value, to: &models)
            case "--worker": try Self.add(value, to: &workers)
            case "--clauses":
                let parts = value.split(separator: "=").map(String.init)
                guard let choice = parts.last, ["on", "off"].contains(choice), parts.count <= 2 else {
                    throw BenchError("--clauses needs on or off")
                }
                clauses[parts.count == 2 ? parts[0] : ""] = choice == "on"
            case "--parts": parts = Set(try Self.list(value, for: option) { Part(rawValue: $0) })
            case "--rounds": rounds = try Self.count(value, for: option)
            case "--lengths":
                lengths = try Self.list(value, for: option) {
                    ["1.5", "5", "15", "20", "paused", "classic"].contains($0) ? $0 : nil
                }
            case "--gaps":
                gapsMs = try Self.list(value, for: option) { Double($0).flatMap { (0...60_000).contains($0) ? $0 : nil } }
            case "--cold": coldRuns = try Self.count(value, for: option)
            case "--sets": sets = try Self.list(value, for: option) { AccuracySet(rawValue: $0) }
            case "--split": split = try Self.list(value, for: option) { AccuracyClip.Split(rawValue: $0) }[0]
            case "--insert": route = try Self.list(value, for: option) { Route(rawValue: $0) }[0]
            case "--settle":
                settleSeconds = try Self.list(value, for: option) { Double($0).flatMap { (0...60).contains($0) ? $0 : nil } }[0]
            case "--pressure": pressureGB = try Self.count(value, for: option)
            case "--seed": seed = UInt64(try Self.count(value, for: option))
            case "--clips": clips = URL(fileURLWithPath: value)
            case "--classic": classicClips = URL(fileURLWithPath: value)
            case "--manifests": manifests = URL(fileURLWithPath: value)
            case "--output": output = value
            default: throw BenchError("unknown option \(option)\n\(Self.usage)")
            }
        }

        let labels = Set([engines, models, workers].flatMap(\.keys) + clauses.keys).subtracting([""]).sorted()
        guard labels.count != 1, labels.count <= 2 else { throw BenchError("a comparison needs exactly two names") }
        sides = try (labels.isEmpty ? [""] : labels).map { label in
            func file(_ files: [String: URL], _ option: String) throws -> URL {
                guard let file = files[label] ?? files[""] else {
                    throw BenchError("\(option) is missing\(label.isEmpty ? "" : " for \(label)")")
                }
                guard FileManager.default.fileExists(atPath: file.path) else {
                    throw BenchError("no such file: \(file.path)")
                }
                return file
            }
            return Side(
                label: label.isEmpty ? "Cadence" : label, engine: try file(engines, "--engine"),
                worker: try file(workers, "--worker"), model: try file(models, "--model"),
                joinsClauses: clauses[label] ?? clauses[""] ?? false)
        }
    }

    private static func add(_ value: String, to files: inout [String: URL]) throws {
        let parts = value.split(separator: "=", maxSplits: 1).map(String.init)
        guard let path = parts.last else { throw BenchError("a path is empty") }
        // Absolute, because the worker may run in another folder.
        files[parts.count == 2 ? parts[0] : ""] = URL(fileURLWithPath: path).absoluteURL
    }

    private static func list<Item>(_ value: String, for option: String, _ read: (String) -> Item?) throws -> [Item] {
        let items = try value.split(separator: ",").map { word in
            guard let item = read(String(word)) else { throw BenchError("\(option) does not know \(word)") }
            return item
        }
        guard !items.isEmpty else { throw BenchError("\(option) is empty") }
        return items
    }

    private static func count(_ value: String, for option: String) throws -> Int {
        guard let number = Int(value), number > 0 else { throw BenchError("\(option) needs a number above 0") }
        return number
    }
}
