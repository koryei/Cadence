import AVFAudio
import AppKit
import ApplicationServices

/// The two permissions Cadence needs, and the way to each one's switch.
@MainActor
public enum Permissions {
    public enum Microphone: Sendable { case notAsked, granted, denied }

    public enum SettingsPage: String, Sendable {
        case microphone = "Privacy_Microphone"
        case accessibility = "Privacy_Accessibility"
        case contacts = "Privacy_Contacts"
    }

    public static var microphone: Microphone {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        case .undetermined: .notAsked
        @unknown default: .denied
        }
    }

    /// macOS asks only once. After a refusal this returns false at once, and the
    /// user has to change it in System Settings.
    public static func requestMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    public static var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// Adds Cadence to the list in System Settings, so that the user only has to
    /// flip its switch, and shows macOS's own explanation.
    public static func requestAccessibility() {
        // The value of `kAXTrustedCheckOptionPrompt`, which Swift 6 considers
        // unsafe to read because C declares it as changeable.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    public static func openSettings(_ page: SettingsPage) {
        let address = "x-apple.systempreferences:com.apple.preference.security?\(page.rawValue)"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    /// Reports when Accessibility may have been switched on or off for any app.
    /// macOS does not document this message, so setup also checks by itself.
    public static func onAccessibilityChange(_ action: @escaping @MainActor () -> Void) -> Any {
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.accessibility.api"), object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                // The message arrives slightly before the change itself.
                try? await Task.sleep(for: .milliseconds(300))
                action()
            }
        }
    }
}
