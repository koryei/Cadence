import CadenceCore
import Foundation
import Synchronization

/// Starting at login is not here: macOS keeps that setting itself, and the user
/// can change it in System Settings.
public struct Settings: Codable, Sendable, Equatable {
    public var hotkey = HotkeyChoice.rightOption
    /// The user has been through the welcome page.
    public var hasStartedSetup = false
    public var hasFinishedSetup = false
    public var updatesAutomatically = true
    public var hasSkippedContacts = false

    public init() {}

    /// Reads each setting on its own, so that one bad value, or a setting from
    /// another version of Cadence, does not reset the rest.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hotkey = (try? values.decode(HotkeyChoice.self, forKey: .hotkey)) ?? .rightOption
        hasStartedSetup = (try? values.decode(Bool.self, forKey: .hasStartedSetup)) ?? false
        hasFinishedSetup = (try? values.decode(Bool.self, forKey: .hasFinishedSetup)) ?? false
        updatesAutomatically =
            (try? values.decode(Bool.self, forKey: .updatesAutomatically)) ?? true
        hasSkippedContacts = (try? values.decode(Bool.self, forKey: .hasSkippedContacts)) ?? false
    }
}

public final class SettingsStore: Sendable {
    private let url: URL
    private let state: Mutex<Settings>

    public init(directory: URL) {
        url = directory.appendingPathComponent("settings.json")
        let saved = (try? Data(contentsOf: url))
            .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
        state = Mutex(saved ?? Settings())
    }

    public var current: Settings { state.withLock { $0 } }

    /// The change applies at once, even if saving it fails.
    public func update(_ change: (inout Settings) -> Void) throws {
        let settings = state.withLock { settings in
            change(&settings)
            return settings
        }
        try PrivateFiles.writeAtomically(JSONEncoder().encode(settings), to: url)
    }
}
