import ServiceManagement

/// Starting Cadence at login. macOS keeps this setting, so it is always read
/// from there.
@MainActor
public enum LoginItem {
    public enum State: Sendable { case off, on, needsApproval }

    public static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        case .notRegistered, .notFound: .off
        @unknown default: .off
        }
    }

    public static func set(_ isOn: Bool) throws {
        if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    public static func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
