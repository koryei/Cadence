import BenchCore
import Foundation

/// Runs every measurement, one at a time, and collects the results.
@MainActor
final class Benchmark {
    /// Never-used copies tried per engine and model. The first is "the very
    /// first run"; the others show whether it was typical.
    private static let firstRunSamples = 3
    /// Idle time before each `afterPause` run, as between real dictations.
    private static let idleSeconds = 3.0

    private let settings: Settings
    private let clips: [Clip]
    private let destination: any TextDestination
    private let workFolder: URL
    private let history: HistoryFile
    private var random: SeededGenerator

    private(set) var runs: [RunRecord] = []
    private(set) var conditions: [Conditions] = []

    init(settings: Settings, clips: [Clip], destination: any TextDestination, workFolder: URL) throws {
        self.settings = settings
        self.clips = clips
        self.destination = destination
        self.workFolder = workFolder
        history = try HistoryFile(at: workFolder.appending(path: "history.txt"))
        random = SeededGenerator(seed: settings.seed)
    }

    func runAll() throws {
        conditions.append(.now("before"))
        for experiment in RunRecord.Experiment.allCases {
            try measureFirstRuns(experiment)
        }
        for experiment in RunRecord.Experiment.allCases {
            warmUp(experiment)
            for round in 1...settings.rounds {
                measureRound(experiment, .warm, round: round)
                conditions.append(.now("\(experiment.rawValue) round \(round)"))
                Thread.sleep(forTimeInterval: settings.pauseSeconds)
            }
        }
        measureRound(.wholePath, .afterPause, round: 1)
        conditions.append(.now("after"))
    }

    /// One pass over all clips in a new shuffled order. Models take turns going
    /// first, and engines swap places on every clip, so that neither always
    /// gets the cooler or quieter computer.
    private func measureRound(_ experiment: RunRecord.Experiment, _ phase: RunRecord.Phase, round: Int) {
        let models = round.isMultiple(of: 2) ? settings.models.reversed() : settings.models
        for model in models {
            for (index, clip) in clips.shuffled(using: &random).enumerated() {
                let engines = (index + round).isMultiple(of: 2) ? settings.engines.reversed() : settings.engines
                for engine in engines {
                    if phase == .afterPause { Thread.sleep(forTimeInterval: Self.idleSeconds) }
                    let record = RunRecord(
                        experiment: experiment, phase: phase, engine: engine.label, model: model.label,
                        clip: clip, round: round)
                    measure(record, clip, EngineRunner(engine: engine.file, model: model.file))
                }
            }
        }
        print("\(experiment.rawValue) \(phase.rawValue) round \(round) done")
    }

    /// Copies the engine and model so that macOS has never run this engine file
    /// and must read the model from the drive. This is close to the first
    /// dictation after installing, but may be a little faster: macOS also keeps
    /// a shared cache of prepared GPU code, which we cannot clear safely.
    private func measureFirstRuns(_ experiment: RunRecord.Experiment) throws {
        for sample in 1...Self.firstRunSamples {
            for engine in settings.engines {
                for model in settings.models {
                    let folder = workFolder.appending(path: "first-\(UUID().uuidString)")
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    defer { try? FileManager.default.removeItem(at: folder) }
                    let engineCopy = folder.appending(path: "engine-\(UUID().uuidString)")
                    let modelCopy = folder.appending(path: "model.bin")
                    try FileManager.default.copyItem(at: engine.file, to: engineCopy)
                    try FileManager.default.copyItem(at: model.file, to: modelCopy)
                    // Spread the samples over short, medium and long clips.
                    let clip = clips[(sample - 1) * (clips.count - 1) / max(Self.firstRunSamples - 1, 1)]
                    let record = RunRecord(
                        experiment: experiment, phase: .first, engine: engine.label, model: model.label,
                        clip: clip, round: sample)
                    measure(record, clip, EngineRunner(engine: engineCopy, model: modelCopy))
                }
            }
        }
    }

    private func warmUp(_ experiment: RunRecord.Experiment) {
        for engine in settings.engines {
            for model in settings.models {
                let record = RunRecord(
                    experiment: experiment, phase: .warmUp, engine: engine.label, model: model.label,
                    clip: clips[0], round: 0)
                measure(record, clips[0], EngineRunner(engine: engine.file, model: model.file))
            }
        }
    }

    /// Times one run. A failure is recorded and counted, never hidden.
    private func measure(_ empty: RunRecord, _ clip: Clip, _ runner: EngineRunner) {
        var record = empty
        do {
            let audio = settings.clips.appending(path: "\(clip.id).wav")
            switch empty.experiment {
            case .engineAlone:
                let result = try runner.transcribe(audio)
                record.note(result)
                record.totalMs = result.wallMs
            case .wholePath:
                try measureWholePath(&record, audio, runner)
            }
        } catch {
            record.failure = "\(error)"
            print("FAILED \(empty.model) \(clip.id): \(error)")
        }
        runs.append(record)
    }

    private func measureWholePath(_ record: inout RunRecord, _ audio: URL, _ runner: EngineRunner) throws {
        let recording = workFolder.appending(path: "recording-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: recording) }
        let recorder = try ClipRecorder(playing: audio, recordingTo: recording)
        try destination.clear()

        // The key is released here.
        var watch = Stopwatch()
        try recorder.finish()
        let finishMs = watch.lapMs()
        let result = try runner.transcribe(recording)
        let engineMs = watch.lapMs()
        let text = PlaceholderCleanup.apply(to: result.text)
        let cleanupMs = watch.lapMs()
        try history.save(text)
        let historyMs = watch.lapMs()
        try destination.insertAndConfirm(text)
        let insertMs = watch.lapMs()
        // The whole text has been read back from the field here.
        record.totalMs = watch.totalMs()

        record.note(result)
        record.stages = .init(
            finishRecordingMs: finishMs, engineMs: engineMs, cleanupMs: cleanupMs, historyMs: historyMs,
            insertMs: insertMs)
    }
}
