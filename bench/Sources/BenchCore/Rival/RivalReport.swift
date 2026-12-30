import Foundation

/// Turns a run into short tables. It only sums up; every clip is in the JSON
/// file, which is the one to re-score from.
public struct RivalReport: Sendable {
    public let results: RivalResults

    public init(results: RivalResults) { self.results = results }

    public func markdown() -> String {
        var parts = [heading(), latency(), accuracy(), memory(), failures(), everyClip()]
        if let reason = results.stoppedEarly {
            parts.insert("**Stopped early: \(reason). Everything measured until then is kept.**", at: 1)
        }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n"
    }

    private var name: String { results.surroundings.app.name }

    private func heading() -> String {
        let surrounding = results.surroundings
        let app = surrounding.app
        return """
            # Rival dictation benchmark, \(app.name) \(app.version)

            - \(surrounding.macModel), \(surrounding.chip), macOS \(surrounding.macOS)
            - App: \(app.name) \(app.version), \(app.processing) processing
            - Network: \(app.network)
            - Sound played into "\(surrounding.device)", which was the default input for the run
            - Hotkey \(surrounding.hotkey), \(surrounding.style.rawValue); up to \(number(surrounding.timeoutSeconds)) s for text; \(number(surrounding.settleSeconds)) s quiet before each clip
            - \(results.runs.count) clips, \(results.failures) failed, took \(number(results.busySeconds / 60, 1)) minutes
            """
    }

    private func latency() -> String {
        let times = results.runs.compactMap(\.latencyMs)
        guard let summary = RivalLatencySummary(times: times, failed: results.runs.count - times.count) else { return "" }
        let rows = [[
            name, "\(summary.clips)", "\(summary.failed)", number(summary.medianMs), number(summary.p95Ms),
            number(summary.maxMs), number(summary.meanMs), percent(summary.shareUnderLimit),
        ]]
        return table(
            "From letting go of the key until text appeared, in ms",
            ["app", "clips", "failed", "median", "p95", "max", "mean", "under \(number(summary.limitMs)) ms"], rows)
    }

    private func accuracy() -> String {
        guard let summary = RivalAccuracySummary(results.runs) else { return "" }
        let words = summary.wordErrors
        let row = [
            name, percent(summary.zeroEditRate), percent(summary.cleanWordShare), percent(words.rate),
            "\(percent(words.interval.low)) to \(percent(words.interval.high))", "\(words.edits) of \(words.words)",
            "\(words.clips)",
        ]
        let note = """
            Zero edit rate counts text a person could send without changing anything: \
            capitals and punctuation count, surrounding whitespace does not, and failed clips \
            stay in the count. Clips with no word errors ignore capitals and punctuation, so \
            that figure is always the kinder of the two.
            """
        return [
            table(
                "Accuracy",
                ["app", "zero edit rate", "clips with no word errors", "word error rate", "95% interval",
                 "wrong words", "clips"], [row]), note,
        ].joined(separator: "\n\n")
    }

    private func memory() -> String {
        let measured = results.runs.compactMap(\.memory)
        guard let first = measured.first else { return "" }
        let peak = measured.map(\.peakMB).max() ?? first.peakMB
        let average = measured.reduce(0) { $0 + $1.averageMB } / Double(measured.count)
        let rows = [[
            name, "\(measured.count)", "\(measured.reduce(0) { $0 + $1.samples })", number(average, 1), number(peak, 1),
            peak < first.limitMB ? "yes" : "no", number(measured.map(\.longestGapMs).max(), 1),
        ]]
        return table(
            "Memory while dictating, in MB",
            ["app", "clips", "readings", "average", "peak", "under \(number(first.limitMB)) MB", "longest gap (ms)"],
            rows)
    }

    private func failures() -> String {
        let rows = results.runs.filter { $0.outcome == .failed }.map { [$0.clip, $0.failure ?? "no reason recorded"] }
        return table("Clips that failed", ["clip", "why"], rows)
    }

    private func everyClip() -> String {
        let rows = results.runs.map { run -> [String] in
            [
                run.clip, number(run.latencyMs, 0), run.zeroEdit.isZero ? "yes" : "no", "\(run.zeroEdit.edits)",
                "\(run.wordErrors.edits)", number(run.memory?.peakMB, 1), cell(run.heard),
            ]
        }
        return table(
            "Every clip", ["clip", "ms", "zero edit", "edits", "word edits", "peak MB", "what it wrote"], rows)
    }

    /// A table cell cannot hold a line break or a column separator.
    private func cell(_ text: String) -> String {
        let flattened = text.replacingOccurrences(of: "\n", with: " ")
        return flattened.isEmpty ? "(nothing)" : flattened.replacingOccurrences(of: "|", with: "\\|")
    }

    private func number(_ value: Double?, _ digits: Int = 0) -> String {
        value.map { String(format: "%.\(digits)f", $0) } ?? "–"
    }

    private func percent(_ share: Double) -> String { String(format: "%.2f%%", share * 100) }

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
