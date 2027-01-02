import BenchCore
import Foundation

/// Turns the results into short tables. It only sums up; every single run is in
/// the JSON file.
struct Report {
    let results: Results
    private var sides: [String] { results.sides.map(\.label) }

    func markdown() -> String {
        var parts = [heading(), latency(), rest(), stages(), memory(), bursts(), resampling(), accuracy()]
        if let reason = results.stoppedEarly { parts.insert("**Stopped early: \(reason)**", at: 1) }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n"
    }

    private func heading() -> String {
        let machine = results.machine
        func seen(_ value: KeyPath<Conditions, String>) -> String {
            Set(results.conditions.map { $0[keyPath: value] }).sorted().joined(separator: ", ")
        }
        return """
            # Cadence performance, \(results.mode.rawValue) run

            - \(machine.chip), \(machine.memoryGB) GB, \(machine.cores) cores, macOS \(machine.macOS)
            - Power: \(seen(\.powerSource)), low power mode \(machine.lowPowerMode ? "on" : "off")
            - During the run: heat \(seen(\.thermalState)), memory pressure \(seen(\.memoryPressure))
            - Text goes to: \(results.route.rawValue). Memory taken away: \(results.pressureGB ?? 0) GB
            - Model read from its prepared file, as in the app: \(readInPlace())
            - Took \(number(results.busySeconds / 60, 1)) minutes
            """
    }

    private func readInPlace() -> String {
        sides.map { side in
            (results.readInPlace[side] == true ? "yes" : "**no, so memory is higher than in the app**")
                + (sides.count > 1 ? " (\(side))" : "")
        }.joined(separator: ", ")
    }

    private func latency() -> String {
        var rows: [[String]] = []
        for kind in [SpeedRun.Kind.speed, .cold] {
            let runs = results.speed.filter { $0.kind == kind }
            var groups: [String] = []
            for run in runs where !groups.contains(run.group) { groups.append(run.group) }
            // Shortest first; "classic" mixes lengths and comes last.
            groups.sort { Double($0.dropLast(2)) ?? .infinity < Double($1.dropLast(2)) ?? .infinity }
            for group in groups {
                for side in sides {
                    let own = runs.filter { $0.group == group && $0.side == side }
                    let times = own.compactMap(\.stages.releaseToVisible)
                    let failed = own.count - times.count
                    let summary = Statistics.summarise(times, failures: failed, limitMs: 500)
                    rows.append([
                        kind == .cold ? "first run, \(group)" : group, side, number(summary?.medianMs),
                        number(summary?.p95Ms), number(summary?.maxMs), "\(own.count)", "\(failed)",
                        summary.map { number($0.shareUnderLimit * 100, 1) + "%" } ?? "0.0%",
                    ])
                }
            }
        }
        return table(
            "Key release until the text is visible, in ms",
            ["clips", "side", "median", "p95", "max", "count", "failed", "under 500 ms"], rows)
    }

    /// The wait depends on how much was left to transcribe, and so on the speaker's pauses.
    private func rest() -> String {
        let rows = AppTimings.Rest.allCases.flatMap { rest in
            sides.compactMap { side -> [String]? in
                let runs = results.speed.filter { $0.kind == .speed && $0.side == side && $0.trace.app.rest == rest }
                guard !runs.isEmpty else { return nil }
                let times = runs.compactMap(\.stages.releaseToVisible)
                return [
                    rest.rawValue, side, "\(runs.count)",
                    number(Statistics.median(of: runs.map { $0.trace.app.soundLeft ?? 0 }), 1),
                    number(Statistics.median(of: times)), number(Statistics.percentile(95, of: times)),
                    "\(times.count { $0 <= 100 })",
                ]
            }
        }
        return table(
            "What was left to transcribe at the release, over all speed clips",
            ["left", "side", "count", "median sound left (s)", "median ms", "p95 ms", "within 100 ms"], rows)
    }

    private func stages() -> String {
        let rows = StageTimes.columns.map { column in
            [column.name] + sides.flatMap { side -> [String] in
                let values = results.speed.filter { $0.kind == .speed && $0.side == side }
                    .compactMap { column.value($0.stages) }
                return [number(Statistics.median(of: values), 2), number(Statistics.percentile(95, of: values), 2)]
            }
        }
        guard results.speed.contains(where: { $0.kind == .speed }) else { return "" }
        return table("Stages over all speed clips, in ms", ["stage"] + sides.flatMap { ["\($0) median", "\($0) p95"] }, rows)
    }

    private func memory() -> String {
        let rows = sides.compactMap { side -> [String]? in
            let runs = results.speed.filter { $0.kind == .speed && $0.side == side }.compactMap(\.memory)
            guard !runs.isEmpty else { return nil }
            let active = runs.reduce(0) { $0 + $1.activeSeconds }
            func average(_ value: KeyPath<MemorySummary, Double>) -> Double {
                runs.reduce(0) { $0 + $1[keyPath: value] * $1.activeSeconds } / active
            }
            func highest(_ value: KeyPath<MemorySummary, Double>) -> Double? { runs.map { $0[keyPath: value] }.max() }
            return [
                side, number(Statistics.median(of: runs.compactMap(\.idleMB)), 1), number(average(\.averageMB), 1),
                number(highest(\.peakMB), 1), number(average(\.averageResidentMB), 1),
                number(highest(\.peakResidentMB), 1), number(highest(\.engineLifetimeMaxMB), 1),
                number(highest(\.hostLifetimeMaxMB), 1), number(highest(\.longestGapMs), 1),
            ]
        }
        return table(
            "Memory of Cadence's code and the engine together, in MB",
            ["side", "idle", "average while active", "peak", "average resident", "peak resident",
             "engine's own maximum", "host's own maximum", "longest gap between samples (ms)"], rows)
    }

    private func bursts() -> String {
        var gaps: [Double] = []
        for run in results.bursts where !gaps.contains(run.gapMs) { gaps.append(run.gapMs) }
        let rows = gaps.flatMap { gap in
            sides.map { side -> [String] in
                let runs = results.bursts.filter { $0.gapMs == gap && $0.side == side }
                let times = runs.flatMap(\.traces).compactMap { StageTimes($0).releaseToVisible }
                return [
                    number(gap), side, "\(runs.reduce(0) { $0 + $1.check.presses })",
                    "\(runs.reduce(0) { $0 + $1.check.dropped.count })",
                    "\(runs.reduce(0) { $0 + $1.check.mixedUp.count })", number(Statistics.median(of: times)),
                    number(Statistics.percentile(95, of: times)), number(times.max()),
                    number(runs.compactMap { $0.memory?.peakMB }.max(), 1),
                ]
            }
        }
        return table(
            "Bursts close together (gap from key release to next press, times in ms)",
            ["gap", "side", "presses", "dropped", "mixed up", "median", "p95", "max", "peak MB"], rows)
    }

    private func resampling() -> String {
        let rows = results.resampling.flatMap { run in
            run.times.map { time in
                [number(time.seconds, 1), run.side, number(time.pieceMedianMs, 3), number(time.pieceMaxMs, 3),
                 number(time.totalMs, 2), number(time.drainMedianMs, 3), number(time.drainMaxMs, 3)]
            }
        }
        return table(
            "Resampling 48 kHz sound, in ms",
            ["seconds", "side", "piece median", "piece max", "all pieces", "drain median", "drain max"], rows)
    }

    private func accuracy() -> String {
        guard !results.accuracyTables.isEmpty else { return "" }
        func percent(_ share: Double) -> String { number(share * 100, 2) }
        let rows = results.accuracyTables.flatMap { table in
            sides.compactMap { side -> [String]? in
                table.sides[side].map {
                    [table.set.rawValue, side, percent($0.rate), "\(percent($0.interval.low)) to \(percent($0.interval.high))",
                     "\($0.edits) of \($0.words)", "\($0.lastWordsMissing) of \($0.clips)"]
                }
            }
        }
        let comparisons = results.accuracyTables.compactMap { table in
            table.comparison.map {
                [table.set.rawValue, "\($0.better)", "\($0.worse)", "\($0.same)", number($0.pValue, 4),
                 percent($0.rateChange), "\(percent($0.interval.low)) to \(percent($0.interval.high))"]
            }
        }
        let note = results.split == .tune
            ? "These are the `tune` clips. Use them to try things out, not as a result: that takes `held-out`."
            : "These are the `held-out` clips."
        return [
            table("Word error rate, in %", ["set", "side", "rate", "95% interval", "wrong words", "last word missing"], rows),
            note,
            table(
                "\(sides.last ?? "B") compared with \(sides.first ?? "A"), clip by clip",
                ["set", "better", "worse", "same", "p-value", "rate change (points)", "95% interval"], comparisons),
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private func number(_ value: Double?, _ digits: Int = 0) -> String {
        value.map { String(format: "%.\(digits)f", $0) } ?? "–"
    }

    private func table(_ title: String, _ head: [String], _ rows: [[String]]) -> String {
        guard !rows.isEmpty else { return "" }
        let widths = head.indices.map { column in ([head] + rows).map { $0[column].count }.max() ?? 0 }
        func line(_ cells: [String]) -> String {
            "| " + zip(cells, widths).map { $0.padding(toLength: $1, withPad: " ", startingAt: 0) }.joined(separator: " | ") + " |"
        }
        let rule = "|" + widths.map { String(repeating: "-", count: $0 + 2) }.joined(separator: "|") + "|"
        return (["## \(title)", "", line(head), rule] + rows.map(line)).joined(separator: "\n")
    }
}
