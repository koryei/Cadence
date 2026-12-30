import Foundation

/// RivalBench's command-line options, checked before anything is measured.
public struct RivalSettings: Sendable {
    public static let usage = """
        usage: RivalBench --config PATH --clips FOLDER [--app NAME] [--output PREFIX] [--plan] [--help]

        Times a real dictation app on the clips in a manifest. For each clip it
        presses the app's hotkey, plays the sound into a virtual microphone, waits
        for text to appear at the cursor, reads it back, and records how long it
        took and what it said. The same code measures Cadence, so our figures and
        a rival's come from one instrument.

        Before the first run:
          1. Install BlackHole 2ch (https://existential.audio/blackhole/). It is a
             virtual sound device: sound played into it comes back as a
             microphone. This tool installs nothing and downloads nothing.
          2. Give the program you start this from Accessibility permission, under
             System Settings > Privacy & Security > Accessibility. It needs it to
             press the hotkey and to read the text field.
          3. Give the app under test Microphone permission, and its own
             Accessibility permission if it asks for one. This tool cannot grant
             or read another app's permissions.
          4. Open the app under test and click into a text field. The run stops if
             the app is not in front, because the text would go somewhere else.
          5. Fill in the app's name, version, whether it works on the Mac or in
             the cloud, and the network you are on, in the config. Start from
             bench/rivals.example.json.

        The run makes the virtual device the default input for as long as it
        measures, and puts the previous device back on every exit path, including
        Ctrl-C.

        Options:
          --config PATH    apps to measure (default bench/rivals.json)
          --clips FOLDER   manifest.json and its sound files (default vendor/rival-clips)
          --app NAME       which app in the config to measure; needed when it lists several
          --output PREFIX  where the .md and .json go (default bench/results/rival-APP-DATE)
          --plan           show what would run, without touching sound or other apps
          --help           this text
        """

    public private(set) var config = URL(fileURLWithPath: "bench/rivals.json")
    public private(set) var clips = URL(fileURLWithPath: "vendor/rival-clips")
    public private(set) var app: String?
    public private(set) var output: String?
    public private(set) var onlyPlan = false
    public private(set) var help = false
    /// True when no config was named and the example stood in for it.
    public private(set) var usedExampleConfig = false

    public init(arguments: [String]) throws {
        var namedConfig = false
        var remaining = arguments[...]
        while let option = remaining.popFirst() {
            switch option {
            case "--help", "-h":
                help = true
            case "--plan":
                onlyPlan = true
            default:
                guard let value = remaining.popFirst() else {
                    throw BenchError("\(option) needs a value\n\n\(Self.usage)")
                }
                switch option {
                case "--config":
                    config = URL(fileURLWithPath: value)
                    namedConfig = true
                case "--clips": clips = URL(fileURLWithPath: value)
                case "--app": app = value
                case "--output": output = value
                default: throw BenchError("unknown option \(option)\n\n\(Self.usage)")
                }
            }
        }
        guard help || !arguments.isEmpty else { throw BenchError(Self.usage) }
        // So that `bench/rival.sh --plan` says something useful before anyone has
        // written a config of their own.
        if !help, !namedConfig, !FileManager.default.fileExists(atPath: config.path) {
            let example = URL(fileURLWithPath: "bench/rivals.example.json")
            if FileManager.default.fileExists(atPath: example.path) {
                config = example
                usedExampleConfig = true
            }
        }
    }

    /// The manifest sits in the clips folder, next to the sound it describes.
    public var manifest: URL { clips.appendingPathComponent("manifest.json") }
}

/// Exactly what a run will do, decided before anything is pressed or played.
///
/// `--plan` prints every app the config lists, because a plan costs nothing. A
/// run measures one, because each app has to be in front with its own text
/// field ready.
public struct RivalPlan: Sendable {
    public let settings: RivalSettings
    public let config: RivalConfig
    public let apps: [RivalAppSettings]
    /// Nil when the manifest could not be read. A plan says why; a run refuses.
    public let clips: [RivalClip]?
    public let clipsProblem: String?

    public init(settings: RivalSettings) throws {
        let config = try RivalConfig.load(from: settings.config)
        self.settings = settings
        self.config = config
        if let name = settings.app {
            apps = [try config.app(named: name)]
        } else if settings.onlyPlan {
            apps = config.apps
        } else {
            apps = [try config.app(named: nil)]
        }
        var loadedClips: [RivalClip]?
        var problem: String?
        do {
            let clips = try RivalManifest.load(from: settings.manifest)
            // Checked now, so a missing sound file shows up before anyone sits
            // down to run 24 clips.
            if let missing = clips.map({ RivalManifest.file(for: $0, in: settings.clips) })
                .first(where: { !FileManager.default.fileExists(atPath: $0.path) })
            {
                problem = "no sound file at \(missing.path)"
            } else {
                loadedClips = clips
            }
        } catch let error as BenchError {
            problem = error.description
        } catch {
            problem = "\(error)"
        }
        clips = loadedClips
        clipsProblem = problem
    }

    /// What a run needs: one app and every clip, or a refusal.
    public func runPlan() throws -> (app: RivalAppSettings, clips: [RivalClip]) {
        if let clipsProblem { throw BenchError(clipsProblem) }
        guard let clips, let app = apps.first, apps.count == 1 else {
            throw BenchError("a run measures one app and needs at least one clip")
        }
        return (app, clips)
    }

    /// Roughly how long one app takes: the sound itself, a moment to press and
    /// let go, a second to see the text, and the quiet time before each clip.
    public func estimatedMinutes(for app: RivalAppSettings) -> Double? {
        guard let clips else { return nil }
        let sound = clips.reduce(0.0) { $0 + ($1.seconds ?? 6) }
        return (sound + Double(clips.count) * (1.2 + config.settleSeconds)) / 60
    }

    public func outputPrefix(for app: RivalAppSettings) -> String {
        settings.output ?? "bench/results/rival-\(app.id)-DATE"
    }

    /// What `--plan` prints. Nothing here touches sound or another app.
    public func lines() -> [String] {
        var lines: [String] = []
        if settings.usedExampleConfig {
            lines.append(
                "note: bench/rivals.json does not exist, so bench/rivals.example.json is being used. Copy it to bench/rivals.json and fill in the apps you have")
        }
        if let clipsProblem {
            lines.append("clips: MISSING. \(clipsProblem)")
        } else if let clips {
            lines.append(
                "clips: \(clips.count) from \(settings.manifest.path), sound in \(settings.clips.path)")
        }
        for app in apps {
            lines += [
                "",
                "Rival run: \(app.name) \(app.version), \(app.processing.rawValue) processing",
                "  hotkey: \(app.hotkey.name) (\(app.style.rawValue))",
                "  device: sound played into \"\(config.device)\", which becomes the default input for the run",
                "  each clip: press, play, let go, wait up to \(Self.number(config.timeoutSeconds)) s for text",
                "  quiet before each clip: \(Self.number(config.settleSeconds)) s",
                "  memory: the app and its helpers read every 2 ms, from the press until the text is read",
                estimatedMinutes(for: app).map { "  together: about \(Self.number($0)) min" }
                    ?? "  together: unknown until the clips are there",
                "  output: \(outputPrefix(for: app)).md and .json",
                "  checked before it starts: Accessibility, microphone access, the sound device,",
                "    that \(app.name) is in front, and that every clip has reference text and a sound file",
            ]
        }
        return lines
    }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }
}
