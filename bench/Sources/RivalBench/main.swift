import BenchCore
import Foundation

/// Appears at once, unlike `print`, also when the output goes to a file.
func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }

func run() throws {
    let settings = try RivalSettings(arguments: Array(CommandLine.arguments.dropFirst()))
    guard !settings.help else {
        say(RivalSettings.usage)
        return
    }
    let plan = try RivalPlan(settings: settings)
    plan.lines().forEach(say)
    // A plan touches nothing: no sound, no other app, no permission.
    if settings.onlyPlan { return }

    let (app, clips) = try plan.runPlan()
    try Permissions.requireAccessibility()
    say(try Permissions.microphoneLine())

    let device = try AudioDevice.find(named: plan.config.device)
    guard AudioDevice.hasInput(device) else {
        throw BenchError(
            "\"\(plan.config.device)\" has no input channels. BlackHole 2ch is both an output and an input device, and both are needed")
    }
    let target = try TargetApp.find(app)
    try target.requireFrontmost()
    let field = TextField(pid: target.pid)
    guard let startingText = field.text() else {
        throw BenchError("no text field can be read in \(target.name). Click into one and start the run again")
    }
    if target.version != app.version {
        say(
            "Note: the config says \(app.name) \(app.version), but the running app says \(target.version). The running version is recorded"
        )
    }
    say(
        "\(target.name) \(target.version) is in front. Its field holds \(startingText.count) characters before the first clip"
    )

    let player = try LoopbackPlayer(device: device)
    let previous = try DefaultInput.remember()
    // Installed before anything changes, so no exit path can leave the person's
    // microphone pointed at a virtual device, or a modifier key held down.
    ExitGuard.install()
    defer { DefaultInput.restore() }
    try AudioDevice.setDefaultInput(device)
    guard AudioDevice.defaultInput() == device else {
        throw BenchError("macOS did not make \"\(plan.config.device)\" the default input, so nothing was measured")
    }
    say(
        "Default input is now \"\(plan.config.device)\"; \"\(AudioDevice.name(of: previous) ?? "the previous device")\" goes back at the end"
    )

    let startedAt = Date()
    let surroundings = RivalSurroundings(
        macModel: MacThisRun.model, chip: MacThisRun.chip, macOS: MacThisRun.macOSVersion,
        app: RivalAppInfo(
            id: app.id, name: app.name, version: target.version, processing: app.processing.rawValue,
            network: app.network),
        device: plan.config.device, hotkey: app.hotkey.name, style: app.style,
        timeoutSeconds: plan.config.timeoutSeconds, settleSeconds: plan.config.settleSeconds, startedAt: startedAt)
    var results = RivalResults(surroundings: surroundings)
    let runner = Runner(
        app: app, clipsFolder: plan.settings.clips, timeoutSeconds: plan.config.timeoutSeconds, target: target,
        player: player, field: field)

    for (index, clip) in clips.enumerated() {
        if index > 0 {
            usleep(useconds_t(max(plan.config.settleSeconds, 0) * 1_000_000))
        }
        let result = runner.run(clip)
        results.add(result)

        let head = "[\(index + 1)/\(clips.count)] \(clip.id)"
        if let failure = result.failure {
            say("\(head): failed, \(failure)")
        } else {
            let peak = String(format: "%.0f", result.memory?.peakMB ?? 0)
            say("\(head): \(Int(result.latencyMs ?? 0)) ms, \(result.zeroEdit.edits) edits, peak \(peak) MB")
        }
        // Text going to another app would make every later clip a lie.
        if !target.isFrontmost {
            results.stoppedEarly = "\(target.name) left the front"
            break
        }
    }
    results.busySeconds = Date().timeIntervalSince(startedAt)
    if results.failures == results.runs.count {
        say(
            "Every clip failed. Check that \(target.name) has Microphone permission, that its hotkey is \(app.hotkey.name), and that its text field is ready"
        )
    }

    let stamp = startedAt.formatted(.iso8601.timeSeparator(.omitted))
    let prefix = settings.output ?? "bench/results/rival-\(app.id)-\(stamp)"
    let prefixURL = URL(fileURLWithPath: prefix)
    try FileManager.default.createDirectory(
        at: prefixURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try results.json().write(to: URL(fileURLWithPath: prefix + ".json"))
    let report = RivalReport(results: results).markdown()
    try Data(report.utf8).write(to: URL(fileURLWithPath: prefix + ".md"))
    say("\n\(report)\nSaved \(prefix).json and .md")
    if let reason = results.stoppedEarly { throw BenchError(reason) }
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
