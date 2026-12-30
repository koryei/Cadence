import AppKit
import SwiftUI

/// One of Cadence's windows. It is built when shown and thrown away when closed,
/// so that a closed window costs no memory.
@MainActor
final class AppWindow: NSObject, NSWindowDelegate {
    private static var openWindows = 0

    private let title: String
    private let size: NSSize
    private let isResizable: Bool
    private let content: () -> AnyView
    private var window: NSWindow?

    init<Content: View>(
        title: String, size: NSSize, isResizable: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.size = size
        self.isResizable = isResizable
        self.content = { AnyView(content()) }
    }

    func show() {
        let window = window ?? make()
        self.window = window
        // The newer `activate()` only asks, and macOS turns down apps without a
        // Dock icon: the window would appear without the keyboard.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    private func make() -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if isResizable { style.insert(.resizable) }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered,
            defer: true)
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: content())
        window.setContentSize(size)
        if isResizable { window.contentMinSize = NSSize(width: 420, height: 320) }
        window.center()
        Self.openWindows += 1
        return window
    }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window = nil
        Self.openWindows -= 1
        // Hands the keyboard back to the app the user was in before.
        if Self.openWindows == 0 { NSApp.hide(nil) }
    }
}
