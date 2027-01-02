import CadenceCore
import Foundation
import Synchronization

/// The two ways of turning speech into text. People see only these names.
public enum DictationMode: String, Codable, Sendable, CaseIterable {
    /// The more accurate one, and what everybody starts with.
    case standard = "default"
    case ultraFast

    public var title: String {
        switch self {
        case .standard: "Default"
        case .ultraFast: "Ultra Fast"
        }
    }

    public var other: DictationMode { self == .standard ? .ultraFast : .standard }
}

/// Starting at login is not here: macOS keeps that setting itself, and the user
/// can change it in System Settings.
public struct Settings: Codable, Sendable, Equatable {
    public var hotkey = HotkeyChoice.rightOption
    public var mode = DictationMode.standard
    /// The user has been through the welcome page.
    public var hasStartedSetup = false
    public var hasFinishedSetup = false
    public var updatesAutomatically = true
    public var hasSkippedContacts = false
    /// Leaves the full stop off one short message in chat apps.
    public var isCasualInChat = false
    /// Starts casual messages with a small letter.
    public var startsCasualLowercase = false
    /// "Start over" and "scratch that" clear what was dictated before them.
    public var clearsByVoice = false
    /// The person's own choices, which outrank what we know about an app.
    public var styleChoices: [StyleChoice] = []

    public init() {}

    /// Reads each setting on its own, so that one bad value, or a setting from
    /// another version of Cadence, does not reset the rest.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hotkey = (try? values.decode(HotkeyChoice.self, forKey: .hotkey)) ?? .rightOption
        mode = (try? values.decode(DictationMode.self, forKey: .mode)) ?? .standard
        hasStartedSetup = (try? values.decode(Bool.self, forKey: .hasStartedSetup)) ?? false
        hasFinishedSetup = (try? values.decode(Bool.self, forKey: .hasFinishedSetup)) ?? false
        updatesAutomatically =
            (try? values.decode(Bool.self, forKey: .updatesAutomatically)) ?? true
        hasSkippedContacts = (try? values.decode(Bool.self, forKey: .hasSkippedContacts)) ?? false
        isCasualInChat = (try? values.decode(Bool.self, forKey: .isCasualInChat)) ?? false
        startsCasualLowercase =
            (try? values.decode(Bool.self, forKey: .startsCasualLowercase)) ?? false
        clearsByVoice = (try? values.decode(Bool.self, forKey: .clearsByVoice)) ?? false
        styleChoices = (try? values.decode([StyleChoice].self, forKey: .styleChoices)) ?? []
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
