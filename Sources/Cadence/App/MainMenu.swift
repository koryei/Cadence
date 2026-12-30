import AppKit

/// Cadence has no visible menu bar of its own. macOS still looks here for
/// shortcuts, and without these Command-C and Command-V would not work in its
/// windows.
@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let menu = NSMenu()
        add("Cadence", to: menu, [
            NSMenuItem(title: "Quit Cadence", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        ])
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        add("Edit", to: menu, [
            NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"),
            redo,
            .separator(),
            NSMenuItem(title: "Cut", action: #selector(NSText.cut), keyEquivalent: "x"),
            NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: "Paste", action: #selector(NSText.paste), keyEquivalent: "v"),
            NSMenuItem(title: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a"),
        ])
        add("Window", to: menu, [
            NSMenuItem(title: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
            NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m"),
        ])
        return menu
    }

    private static func add(_ title: String, to menu: NSMenu, _ items: [NSMenuItem]) {
        let submenu = NSMenu(title: title)
        items.forEach(submenu.addItem)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }
}
