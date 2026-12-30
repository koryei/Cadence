import AppKit

/// Cadence starts without SwiftUI's own app structure, so that nothing heavier
/// than a menu bar icon is loaded until a window or the pill is needed.
@main
@MainActor
enum CadenceApp {
    private static let delegate = AppDelegate()

    static func main() {
        Brand.prepare(fonts: Bundle.main.resourceURL?.appendingPathComponent("Fonts"))
        let app = NSApplication.shared
        app.delegate = delegate
        // No Dock icon until a window opens, also when started without the app bundle.
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
