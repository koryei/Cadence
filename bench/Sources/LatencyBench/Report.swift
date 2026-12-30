import BenchCore
import Foundation

/// Turns the raw runs into tables a person can read.
struct Report {
    let runs: [RunRecord]
    let clips: [Clip]
    let limitMs: Double

    func markdown(machine: Machine, conditions: [Conditions], destination: String, busySeconds: Double) -> String {
        var lines = [
            "# Latency benchmark results", "",
            "- Computer: \(machine.chip), \(machine.cores) cores, \(machine.memoryGB) GB, macOS \(machine.macOS.replacing("Version ", with: "", maxReplacements: 1)), \(machine.powerSource)",
            "- Text went into: \(destination)",
            "- Benchmark ran for \(Int(busySeconds)) s, including pauses",
            "- Load average: \(range(conditions.map(\.loadAverage))); available memory: \(range(conditions.map { Double($0.availableMemoryMB) })) MB",
            "- Heat states seen: \(Set(conditions.map(\.thermalState)).sorted().joined(separator: ", "))", "",
        ]
        for experiment in RunRecord.Experiment.allCases {
            for phase in [RunRecord.Phase.warm, .afterPause] {
                lines += timingTable(experiment, phase)
            }
        }
        lines += firstRunTable() + stageTable() + engineTable() + accuracyAndMemoryTable()
        return lines.joined(separator: "\n") + "\n"
    }

    /// Engine and model pairs, in the order they were first run.
    private var setups: [(engine: String, model: String)] {
        var seen: Set<String> = []
        return runs.filter { seen.insert("\($0.engine)|\($0.model)").inserted }.map { ($0.engine, $0.model) }
    }

    private func select(_ experiment: RunRecord.Experiment, _ phase: RunRecord.Phase, _ setup: (String, String)) -> [RunRecord] {
        runs.filter { ($0.experiment, $0.phase) == (experiment, phase) && ($0.engine, $0.model) == setup }
    }

    private func timingTable(_ experiment: RunRecord.Experiment, _ phase: RunRecord.Phase) -> [String] {
        guard runs.contains(where: { $0.experiment == experiment && $0.phase == phase }) else { return [] }
        var lines = [
            "## \(experiment.rawValue), \(phase.rawValue)", "",
            "| Engine | Model | Clip length | Runs | Median ms | p95 ms | Max ms | Under \(Int(limitMs)) ms | Failures |",
            "|---|---|---|---:|---:|---:|---:|---:|---:|",
        ]
        for setup in setups {
            let all = select(experiment, phase, setup)
            lines.append(timingRow(setup, "all", all))
            for target in Set(clips.map(\.targetSeconds)).sorted() {
                lines.append(timingRow(setup, "~\(text(target)) s", all.filter { $0.targetSeconds == target }))
            }
        }
        return lines + [""]
    }

    private func timingRow(_ setup: (String, String), _ group: String, _ runs: [RunRecord]) -> String {
        let timings = runs.compactMap(\.totalMs)
        let failures = runs.count - timings.count
        guard let summary = Statistics.summarise(timings, failures: failures, limitMs: limitMs) else {
            return "| \(setup.0) | \(setup.1) | \(group) | 0 | - | - | - | 0% | \(failures) |"
        }
        let figures = [summary.medianMs, summary.p95Ms, summary.maxMs].map(text).joined(separator: " | ")
        return "| \(setup.0) | \(setup.1) | \(group) | \(summary.count) | \(figures) | \(text(summary.shareUnderLimit * 100))% | \(failures) |"
    }

    private func firstRunTable() -> [String] {
        var lines = [
            "## First runs with a never-used engine and model copy", "",
            "| Experiment | Engine | Model | Sample | Clip | Total ms | Engine's own load ms | Failure |",
            "|---|---|---|---:|---|---:|---:|---|",
        ]
        for run in runs where run.phase == .first {
            lines.append("| \(run.experiment.rawValue) | \(run.engine) | \(run.model) | \(run.round) | ~\(text(run.targetSeconds)) s | \(run.totalMs.map(text) ?? "-") | \(run.engineStats.map { text($0.loadMs) } ?? "-") | \(run.failure ?? "") |")
        }
        return lines + [""]
    }

    private func stageTable() -> [String] {
        let stages: [(String, KeyPath<RunRecord.Stages, Double>)] = [
            ("Finish recording", \.finishRecordingMs), ("Engine process", \.engineMs),
            ("Placeholder cleanup", \.cleanupMs), ("Save to history", \.historyMs),
            ("Insert and read back", \.insertMs),
        ]
        return partsTable("Whole path by stage", .wholePath) { records in
            stages.map { name, path in (name, records.compactMap { $0.stages?[keyPath: path] }) }
        }
    }

    private func engineTable() -> [String] {
        partsTable("Inside the engine process", .engineAlone) { records in
            let timed = records.compactMap { run in
                run.engineStats.flatMap { stats in run.engineWallMs.map { (stats, wall: $0, ready: run.engineTextReadyMs ?? $0) } }
            }
            return [
                ("Load", timed.map(\.0.loadMs)), ("Mel (sound to features)", timed.map(\.0.melMs)),
                ("Encode", timed.map(\.0.encodeMs)), ("Decode", timed.map(\.0.decodeMs)),
                ("Other work inside the engine", timed.map { $0.0.totalMs - $0.0.loadMs - $0.0.melMs - $0.0.encodeMs - $0.0.decodeMs }),
                ("Before and after the engine's own clock", timed.map { $0.wall - $0.0.totalMs }),
                ("(of which: closing down after the text arrived)", timed.map { $0.wall - $0.ready }),
            ]
        }
    }

    private func partsTable(
        _ title: String, _ experiment: RunRecord.Experiment,
        parts: ([RunRecord]) -> [(name: String, values: [Double])]
    ) -> [String] {
        var lines = [
            "## \(title) (warm runs)", "", "| Engine | Model | Part | Median ms | p95 ms | Max ms |", "|---|---|---|---:|---:|---:|",
        ]
        for setup in setups {
            for part in parts(select(experiment, .warm, setup)) {
                guard let summary = Statistics.summarise(part.values, failures: 0, limitMs: limitMs) else { continue }
                lines.append("| \(setup.engine) | \(setup.model) | \(part.name) | \(text(summary.medianMs)) | \(text(summary.p95Ms)) | \(text(summary.maxMs)) |")
            }
        }
        return lines + [""]
    }

    private func accuracyAndMemoryTable() -> [String] {
        var lines = [
            "## Accuracy and memory", "",
            "| Engine | Model | Word error rate | Wrong / total words | Clips whose text changed between runs | Peak footprint MB | Peak resident MB |",
            "|---|---|---:|---:|---:|---:|---:|",
        ]
        for setup in setups {
            let mine = runs.filter { ($0.engine, $0.model) == setup }
            let texts = Dictionary(grouping: mine.filter { $0.text != nil }, by: \.clip).mapValues { Set($0.compactMap(\.text)) }
            // Each clip counts once, using the text from its first warm run.
            let errors = clips.compactMap { clip in
                select(.engineAlone, .warm, setup).first { $0.clip == clip.id && $0.text != nil }
                    .map { WordErrorRate.compare(reference: clip.transcript, hypothesis: $0.text ?? "") }
            }
            let total = WordErrors(
                edits: errors.map(\.edits).reduce(0, +), referenceWords: errors.map(\.referenceWords).reduce(0, +))
            let changed = texts.values.count { $0.count > 1 }
            let footprint = mine.compactMap(\.peakFootprintMB).max() ?? 0
            let resident = mine.compactMap(\.peakResidentMB).max() ?? 0
            lines.append("| \(setup.engine) | \(setup.model) | \(String(format: "%.2f", total.rate * 100))% | \(total.edits) / \(total.referenceWords) | \(changed) | \(text(footprint)) | \(text(resident)) |")
        }
        return lines
    }

    private func text(_ value: Double) -> String { String(format: "%.1f", value) }

    private func range(_ values: [Double]) -> String { "\(text(values.min() ?? 0)) to \(text(values.max() ?? 0))" }
}
