import BenchCore
import Foundation

/// One dictation of a speed or cold run.
struct SpeedRun: Codable {
    enum Kind: String, Codable {
        /// The first dictation of each side. Saved, but not in the tables.
        case warmUp
        case speed
        /// A never-used copy of the engine and model, with a new worker.
        case cold
    }
    let kind: Kind
    let side, group: String
    let round: Int
    let trace: DictationTrace
    let stages: StageTimes
    let memory: MemorySummary?
    let score: ClipScore?
}

/// One row of short dictations close together.
struct BurstRun: Codable {
    let side: String
    let gapMs: Double
    let traces: [DictationTrace]
    let check: BurstCheck
    let memory: MemorySummary?
}

struct AccuracyRun: Codable {
    let side, clip: String
    let set: AccuracySet
    let text: String
    let usedDraft: Bool
    let clauses: Int?
    let score: ClipScore
    let problem: String?
}

struct ResamplingRun: Codable {
    let side: String
    let times: [ResamplingTimes]
}

struct AccuracyTable: Codable {
    let set: AccuracySet
    let sides: [String: AccuracySummary]
    /// B compared with A, if there are two sides.
    let comparison: PairedComparison?
}

/// Names a file without saying where it is, because results are published.
struct SideFiles: Codable {
    let label, engineSHA256, workerSHA256, modelSHA256: String
}

/// The raw results file: enough to recompute every table.
struct Results: Codable {
    let startedAt: Date
    let machine: Machine
    let mode: PerfSettings.Mode
    let split: AccuracyClip.Split
    let route: PerfSettings.Route
    let pressureGB: Int?
    let seed: UInt64
    let sides: [SideFiles]
    /// By side: whether the engine could read its model from a prepared file, as in the app.
    var readInPlace: [String: Bool] = [:]
    var busySeconds = 0.0
    var conditions: [Conditions] = []
    var resampling: [ResamplingRun] = []
    var speed: [SpeedRun] = []
    var bursts: [BurstRun] = []
    var accuracy: [AccuracyRun] = []
    var accuracyTables: [AccuracyTable] = []
    /// Set if the run was cut short. Everything measured until then is kept.
    var stoppedEarly: String?

    mutating func summariseAccuracy(sets: [AccuracySet], sides: [Side]) {
        accuracyTables = sets.compactMap { set in
            let runs = Dictionary(grouping: accuracy.filter { $0.set == set }, by: \.side)
            guard !runs.isEmpty else { return nil }
            var comparison: PairedComparison?
            if sides.count == 2, let a = runs[sides[0].label], let b = runs[sides[1].label] {
                // By clip, because the sides took turns in going first.
                let other = Dictionary(b.map { ($0.clip, $0.score.errors) }) { first, _ in first }
                let pairs = a.compactMap { run in other[run.clip].map { (run.score.errors, $0) } }
                comparison = PairedComparison(a: pairs.map(\.0), b: pairs.map(\.1))
            }
            return AccuracyTable(
                set: set, sides: runs.compactMapValues { AccuracySummary($0.map(\.score)) }, comparison: comparison)
        }
    }
}
