import AppKit

/// The menu bar icon and its menu.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    enum Status: Equatable {
        case ready(key: String)
        case needsSetup
    }

    struct Actions {
        var status: @MainActor () -> Status
        var lastText: @Sendable () async -> String?
        var openSetup: @MainActor () -> Void
        var openHistory: @MainActor () -> Void
        var openSettings: @MainActor () -> Void
        var transcribeFiles: @MainActor ([URL]) -> Void
        /// The name of the dropped file being transcribed, if there is one.
        var transcribing: @MainActor () -> String?
        var cancelTranscription: @MainActor () -> Void
    }

    private let actions: Actions
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let lastTextItem = NSMenuItem()
    private var lastText: String?

    init(_ actions: Actions) {
        self.actions = actions
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        if let button = item.button {
            _ = FileDropTarget(over: button, onDrop: actions.transcribeFiles)
        }
        updateIcon()
    }

    func updateIcon() {
        let isReady = actions.status() != .needsSetup
        item.button?.image = Mark.menuBarImage(
            description: isReady ? "Cadence" : "Cadence, setup needed")
        // Dimmed, as macOS shows menu bar items that are not working yet.
        item.button?.appearsDisabled = !isReady
    }

    /// Built each time it opens, so nothing has to be kept up to date meanwhile.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        switch actions.status() {
        case .ready(let key):
            let ready = NSMenuItem(title: "Hold \(key) to dictate", action: nil, keyEquivalent: "")
            ready.isEnabled = false
            menu.addItem(ready)
        case .needsSetup:
            menu.addItem(entry("Finish Setup…", #selector(openSetup)))
        }
        if let name = actions.transcribing() {
            let working = NSMenuItem(title: "Transcribing \(name)", action: nil, keyEquivalent: "")
            working.isEnabled = false
            menu.addItem(working)
            menu.addItem(entry("Cancel Transcription", #selector(cancelTranscription)))
        }
        menu.addItem(.separator())

        lastTextItem.title = "Copy Last Dictation"
        lastTextItem.target = self
        lastTextItem.action = #selector(copyLastText)
        show(lastText: lastText)
        menu.addItem(lastTextItem)
        menu.addItem(entry("History…", #selector(openHistory)))
        menu.addItem(.separator())
        menu.addItem(entry("Settings…", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        let quit = entry("Quit Cadence", #selector(NSApplication.terminate), key: "q")
        quit.target = NSApp
        menu.addItem(quit)

        Task { show(lastText: await actions.lastText()) }
    }

    private func show(lastText: String?) {
        self.lastText = lastText
        lastTextItem.isEnabled = lastText != nil
        let preview = lastText?.split(whereSeparator: \.isNewline).joined(separator: " ")
        lastTextItem.subtitle = preview.map { $0.count > 44 ? String($0.prefix(43)) + "…" : $0 }
    }

    private func entry(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func copyLastText() {
        guard let lastText else { return }
        Clipboard.copy(lastText)
    }
    @objc private func cancelTranscription() { actions.cancelTranscription() }
    @objc private func openSetup() { actions.openSetup() }
    @objc private func openHistory() { actions.openHistory() }
    @objc private func openSettings() { actions.openSettings() }
}
