import Foundation

/// One app to measure, as named in the config.
public struct RivalAppSettings: Codable, Sendable, Equatable {
    public enum Processing: String, Codable, Sendable, Equatable {
        /// Everything happens on the Mac.
        case local
        /// Speech leaves the Mac. Recorded, because it changes what a time means.
        case cloud
    }

    /// How the hotkey is used. Holding is what most Mac dictation apps do;
    /// some start on one press and stop on the next.
    public enum Style: String, Codable, Sendable, Equatable {
        case hold, toggle
    }

    /// Short name for the command line: `--app cadence`.
    public let id: String
    public let name: String
    public let version: String
    /// The identifier macOS uses to find the running app and tell whether it is
    /// in front, for example "io.github.koryei.cadence".
    public let bundleIdentifier: String
    public let processing: Processing
    /// Region and connection, in the person's words. Required, because a time
    /// taken on a different connection is a different result.
    public let network: String
    public let hotkey: RivalHotkey
    public let style: Style

    public init(
        id: String, name: String, version: String, bundleIdentifier: String, processing: Processing,
        network: String, hotkey: RivalHotkey, style: Style
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.bundleIdentifier = bundleIdentifier
        self.processing = processing
        self.network = network
        self.hotkey = hotkey
        self.style = style
    }

    /// The same app, as it is written into a result.
    public var info: RivalAppInfo {
        RivalAppInfo(
            id: id, name: name, version: version, processing: processing.rawValue, network: network)
    }
}

/// The whole config file, which names every app that may be measured.
public struct RivalConfig: Codable, Sendable, Equatable {
    /// The virtual device that becomes the default input for the run.
    public let device: String
    /// How long to wait for text after letting go of the key.
    public let timeoutSeconds: Double
    /// Quiet time before each clip, so one dictation cannot run into the next.
    public let settleSeconds: Double
    public let apps: [RivalAppSettings]

    public init(
        device: String = "BlackHole 2ch", timeoutSeconds: Double = 10, settleSeconds: Double = 1,
        apps: [RivalAppSettings]
    ) {
        self.device = device
        self.timeoutSeconds = timeoutSeconds
        self.settleSeconds = settleSeconds
        self.apps = apps
    }

    enum CodingKeys: String, CodingKey {
        case device, apps
        case timeoutSeconds = "timeout_seconds"
        case settleSeconds = "settle_seconds"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        device = try container.decodeIfPresent(String.self, forKey: .device) ?? "BlackHole 2ch"
        timeoutSeconds = try container.decodeIfPresent(Double.self, forKey: .timeoutSeconds) ?? 10
        settleSeconds = try container.decodeIfPresent(Double.self, forKey: .settleSeconds) ?? 1
        apps = try container.decode([RivalAppSettings].self, forKey: .apps)
    }

    public static func load(from url: URL) throws -> RivalConfig {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw BenchError(
                "there is no config at \(url.path). Copy bench/rivals.example.json to bench/rivals.json and fill it in")
        }
        let config: RivalConfig
        do {
            config = try JSONDecoder().decode(RivalConfig.self, from: Data(contentsOf: url))
        } catch let error as BenchError {
            throw error
        } catch {
            throw BenchError("\(url.lastPathComponent) is not a rival config: \(error)")
        }
        return try config.checked()
    }

    /// Refuses a config that could not produce an honest result.
    public func checked() throws -> RivalConfig {
        guard !device.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw BenchError("the config names no sound device")
        }
        guard (1...120).contains(timeoutSeconds) else {
            throw BenchError("timeout_seconds must be between 1 and 120, not \(timeoutSeconds)")
        }
        guard (0...60).contains(settleSeconds) else {
            throw BenchError("settle_seconds must be between 0 and 60, not \(settleSeconds)")
        }
        guard !apps.isEmpty else {
            throw BenchError("the config lists no apps, so there is nothing to measure")
        }
        var seen = Set<String>()
        for app in apps {
            guard !app.id.isEmpty else { throw BenchError("an app in the config has no id") }
            guard seen.insert(app.id).inserted else { throw BenchError("two apps are called \(app.id)") }
            guard !app.name.isEmpty else { throw BenchError("app \(app.id) has no name") }
            guard !app.bundleIdentifier.isEmpty else {
                throw BenchError("app \(app.id) has no bundle_id, so the running app cannot be found")
            }
            guard !app.version.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw BenchError("app \(app.id) has no version. A time from an unknown version is not a result")
            }
            guard !app.network.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw BenchError(
                    "app \(app.id) has no network. Say which region and connection the run used, or the result cannot be compared")
            }
        }
        return self
    }

    /// The one app this run measures. Several apps in a config are measured one
    /// at a time, because each has to be in front with its own text field ready.
    public func app(named name: String?) throws -> RivalAppSettings {
        guard let name else {
            guard apps.count == 1 else {
                let names = apps.map(\.id).joined(separator: ", ")
                throw BenchError("the config lists \(apps.count) apps, so --app has to name one of: \(names)")
            }
            return apps[0]
        }
        guard let app = apps.first(where: { $0.id == name || $0.name.lowercased() == name.lowercased() }) else {
            let names = apps.map(\.id).joined(separator: ", ")
            throw BenchError("the config has no app called \(name). It lists: \(names)")
        }
        return app
    }
}
