import BenchCore
import Foundation

/// Runs every part of the plan, one dictation at a time.
final class Benchmark {
    /// Enough samples before the key press to know the idle memory.
    private static let idleMicroseconds: UInt32 = 100_000

    private struct Runner {
        let side: Side
        let worker: Worker
    }

    private let settings: PerfSettings
    private let sides: [Side]
    private let plan: PerfPlan
    private let target: InsertTarget?
    private var runners: [Runner] = []
    private(set) var results: Results

    /// - Parameter sides: those of the settings, with their models prepared.
    init(
        settings: PerfSettings, sides: [Side], plan: PerfPlan, target: InsertTarget?, results: Results
    ) throws {
        self.settings = settings
        self.sides = sides
        self.plan = plan
        self.target = target
        self.results = results
        for side in sides {
            runners.append(Runner(side: side, worker: try Worker(side, route: settings.route, target: target?.pid)))
        }
    }

    /// Keeps what was measured, even if something goes wrong half-way.
    func runAll() {
        let watch = Stopwatch()
        results.conditions.append(.now("before"))
        do {
            for part in PerfSettings.Part.allCases where settings.parts.contains(part) {
                say("— \(part.rawValue)")
                switch part {
                case .resampling: try measureResampling()
                case .cold: try measureFirstRuns()
                case .speed: try measureSpeed()
                case .bursts: try measureBursts()
                case .accuracy: try measureAccuracy()
                }
                results.conditions.append(.now("after \(part.rawValue)"))
            }
        } catch {
            results.stoppedEarly = "\(error)"
        }
        runners.forEach { $0.worker.stop() }
        results.readInPlace = Dictionary(uniqueKeysWithValues: sides.map { ($0.label, PreparedModels.hasFile($0.model)) })
        results.summariseAccuracy(sets: settings.sets, sides: settings.sides)
        results.busySeconds = watch.totalMs() / 1000
    }

    // MARK: - Parts

    private func measureResampling() throws {
        for runner in runners {
            let times = try runner.worker.run(WorkerCommand(.resample), within: 60).resampling
            results.resampling.append(ResamplingRun(side: runner.side.label, times: times))
        }
    }

    private func measureSpeed() throws {
        var random = SeededGenerator(seed: settings.seed)
        // The first dictation of a new process is slower. It is not what `speed`
        // is about, and `cold` measures it on purpose.
        for runner in runners { try measure(plan.speed[0], .warmUp, round: 0, runner) }
        for round in 1...settings.rounds {
            for (index, clip) in plan.speed.shuffled(using: &random).enumerated() {
                for runner in Turns.order(runners, item: index, round: round) {
                    try measure(clip, .speed, round: round, runner)
                }
            }
            results.conditions.append(.now("speed round \(round)"))
        }
    }

    private func measureFirstRuns() throws {
        let clips = plan.burstRows.joined().map { $0 }
        for sample in 0..<settings.coldRuns {
            for runner in Turns.order(runners, item: sample, round: 0) {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cadence-cold-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: folder) }
                let side = try Self.neverUsedCopy(of: runner.side, in: folder)
                let worker = try Worker(side, route: settings.route, target: target?.pid)
                defer { worker.stop() }
                try measure(clips[sample % clips.count], .cold, round: sample + 1, Runner(side: side, worker: worker))
            }
        }
    }

    /// macOS has never run this copy of the engine and has to read the model
    /// from the drive. It also keeps prepared GPU code in a shared cache, which
    /// cannot be cleared safely, so a real first run may be slower still.
    private static func neverUsedCopy(of side: Side, in folder: URL) throws -> Side {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let engine = folder.appendingPathComponent("\(UUID().uuidString)-\(side.engine.lastPathComponent)")
        let model = folder.appendingPathComponent("model.bin")
        try FileManager.default.copyItem(at: side.engine, to: engine)
        try FileManager.default.copyItem(at: side.model.resolvingSymlinksInPath(), to: model)
        return Side(label: side.label, engine: engine, worker: side.worker, model: model, joinsClauses: side.joinsClauses)
    }

    private func measureBursts() throws {
        let transcripts = Dictionary(plan.burstRows.joined().map { ($0.clip.id, $0.clip.transcript) }) { first, _ in first }
        var item = 0
        for gap in settings.gapsMs {
            for row in plan.burstRows {
                for runner in Turns.order(runners, item: item, round: 0) {
                    let (traces, memory) = try dictate(row, gapMs: gap, runner)
                    let check = BurstCheck(traces, transcripts: transcripts)
                    results.bursts.append(
                        BurstRun(side: runner.side.label, gapMs: gap, traces: traces, check: check, memory: memory))
                    say("\(runner.side.label), \(Int(gap)) ms gap: \(check.dropped.count) of \(check.presses) dropped, \(check.mixedUp.count) mixed up")
                }
                item += 1
            }
        }
    }

    private func measureAccuracy() throws {
        for set in settings.sets {
            for (index, clip) in plan.accuracyClips(in: set).enumerated() {
                let file = WorkerCommand.ClipFile(id: clip.id, path: plan.accuracyFile(clip, in: set).path)
                for runner in Turns.order(runners, item: index, round: 0) {
                    // One engine for each clip, as in the app.
                    let command = WorkerCommand(.dictate, clips: [file], pace: .fast)
                    let trace = try traces(command, seconds: clip.durationSeconds, runner)[0]
                    let text = trace.heardText ?? ""
                    results.accuracy.append(
                        AccuracyRun(
                            side: runner.side.label, clip: clip.id, set: set, text: text, usedDraft: trace.app.usedDraft,
                            clauses: trace.app.clauses, score: ClipScore(reference: clip.transcript, hypothesis: text),
                            problem: trace.problem))
                }
            }
            say("\(set.rawValue) done")
        }
    }

    // MARK: - One dictation or row

    private func measure(_ clip: SpeedClip, _ kind: SpeedRun.Kind, round: Int, _ runner: Runner) throws {
        let (traces, memory) = try dictate([clip], gapMs: nil, runner)
        let stages = StageTimes(traces[0])
        let score = traces[0].heardText.map { ClipScore(reference: clip.clip.transcript, hypothesis: $0) }
        results.speed.append(
            SpeedRun(
                kind: kind, side: runner.side.label, group: clip.group, round: round, trace: traces[0], stages: stages,
                memory: memory, score: score))
        let time = stages.releaseToVisible.map { String(format: "%.0f ms", $0) } ?? "FAILED \(traces[0].problem ?? "")"
        say("\(runner.side.label), \(kind.rawValue), \(clip.group): \(time)")
    }

    private func dictate(
        _ clips: [SpeedClip], gapMs: Double?, _ runner: Runner
    ) throws -> ([DictationTrace], MemorySummary?) {
        // Quiet time, so that dictations do not affect each other.
        usleep(UInt32(settings.settleSeconds * 1_000_000))
        let sampler = MemorySampler(worker: runner.worker.pid)
        usleep(Self.idleMicroseconds)
        let files = clips.map { WorkerCommand.ClipFile(id: $0.clip.id, path: $0.file.path) }
        let seconds = clips.reduce(0) { $0 + $1.clip.durationSeconds + (gapMs ?? 0) / 1000 }
        defer { _ = sampler.finish() }
        let traces = try traces(WorkerCommand(.dictate, clips: files, gapMs: gapMs), seconds: seconds, runner)
        return (traces, MemorySummary(sampler.finish(), pressedAt: traces[0].pressedAt))
    }

    private func traces(_ command: WorkerCommand, seconds: Double, _ runner: Runner) throws -> [DictationTrace] {
        try target?.clear()
        // Longer than Cadence itself waits for a stuck engine.
        var traces = try runner.worker.run(command, within: seconds * 1.5 + 60).dictations
        guard traces.count == command.clips.count else { throw BenchError("the worker lost count of the clips") }
        target?.addVisibleMoments(to: &traces)
        // Someone clicked elsewhere. Going on would only add failures.
        if settings.route.needsOtherProgram, let problem = traces.first(where: { $0.problem?.contains("noTextField") == true }) {
            throw BenchError("the benchmark's window is no longer in front (\(problem.problem ?? ""))")
        }
        return traces
    }
}
