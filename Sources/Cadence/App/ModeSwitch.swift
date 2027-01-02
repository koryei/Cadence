import CadenceMac
import Observation

/// The chosen mode. The menu and Settings both read and change it here, so that they
/// can never disagree.
@MainActor
@Observable
final class ModeSwitch {
    private(set) var mode: DictationMode
    private let settings: SettingsStore
    private let didChange: @MainActor (DictationMode) -> Void

    init(settings: SettingsStore, didChange: @escaping @MainActor (DictationMode) -> Void) {
        mode = settings.current.mode
        self.settings = settings
        self.didChange = didChange
    }

    /// Applies at once and is remembered. A failure to save is thrown after that.
    func choose(_ choice: DictationMode) throws {
        guard choice != mode else { return }
        mode = choice
        defer { didChange(choice) }
        try settings.update { $0.mode = choice }
    }
}
