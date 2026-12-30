import AppKit
import AVFoundation
import ApplicationServices
import BenchCore
import Darwin
import Foundation

/// The Mac a result came from. A time without these is not a result.
enum MacThisRun {
    /// For example "Mac14,5".
    static var model: String { sysctl("hw.model") ?? "unknown Mac" }
    /// For example "Apple M4 Pro".
    static var chip: String { sysctl("machdep.cpu.brand_string") ?? "unknown processor" }
    static var macOSVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// The app under test, as macOS sees it right now.
struct TargetApp {
    let settings: RivalAppSettings
    let running: NSRunningApplication

    var name: String { running.localizedName ?? settings.name }
    var pid: pid_t { running.processIdentifier }

    static func find(_ settings: RivalAppSettings) throws -> TargetApp {
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: settings.bundleIdentifier)
            .filter { !$0.isTerminated }
        guard let running = matches.first(where: { $0.activationPolicy == .regular }) ?? matches.first else {
            throw BenchError(
                "\(settings.name) (\(settings.bundleIdentifier)) is not running. Open it, click into a text field, and try again")
        }
        return TargetApp(settings: settings, running: running)
    }

    /// The version the app really is. The config's version is only a fallback,
    /// because a time from an unknown version says little.
    var version: String {
        guard let url = running.bundleURL, let bundle = Bundle(url: url),
            let short = bundle.infoDictionary?["CFBundleShortVersionString"] as? String, !short.isEmpty
        else { return settings.version }
        return short
    }

    var isFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == running.processIdentifier
    }

    func requireFrontmost() throws {
        guard isFrontmost else {
            throw BenchError(
                "\(name) is not in front, so the text would go to another app. Click \(name), click into a text field, and start the run again")
        }
    }
}

/// The two permissions a run depends on.
enum Permissions {
    /// Accessibility lets this program press a key in another app and read that
    /// app's text field. Without it there is nothing to measure.
    static func requireAccessibility() throws {
        guard AXIsProcessTrusted() else {
            throw BenchError(
                """
                this program does not have Accessibility permission. It needs it to press the \
                app's hotkey and to read the text field. Allow it under System Settings > \
                Privacy & Security > Accessibility, then start the run again. A program has to be \
                started once more after the permission is granted.
                """)
        }
    }

    /// What macOS says about this program's own microphone grant. It is checked
    /// because macOS can withhold the microphone from the program that starts a
    /// run, and a run that cannot hear anything produces numbers that lie.
    ///
    /// A rival app's own grant cannot be read from outside; the failures table
    /// is how that shows up, because every clip it misses is counted.
    static func microphoneLine() throws -> String {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .denied, .restricted:
            throw BenchError(
                """
                macOS is not letting this program use the microphone. It was asked once and \
                refused. Allow it under System Settings > Privacy & Security > Microphone, or start \
                the run from a program that already has it.
                """)
        case .authorized:
            return "Microphone: this program may use it. The app under test needs its own permission, which cannot be read from here"
        case .notDetermined:
            return "Microphone: this program never records and has never asked, so it needs nothing. The app under test needs its own permission"
        @unknown default:
            return "Microphone: macOS reported a state this tool does not know"
        }
    }
}
