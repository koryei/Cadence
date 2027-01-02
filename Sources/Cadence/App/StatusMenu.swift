import AppKit
import CadenceMac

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
        var mode: @MainActor () -> DictationMode
        var chooseMode: @MainActor (DictationMode) -> Void
        var modelUpgrade: @MainActor () -> ModelUpgrade.Status
        var downloadModel: @MainActor () -> Void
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
            menu.addItem(note("Hold \(key) to dictate"))
        case .needsSetup:
            menu.addItem(entry("Finish Setup…", #selector(openSetup)))
        }
        if let name = actions.transcribing() {
            menu.addItem(note("Transcribing \(name)"))
            menu.addItem(entry("Cancel Transcription", #selector(cancelTranscription)))
        }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Mode"))
        for mode in DictationMode.allCases {
            let item = entry(mode.title, #selector(chooseMode))
            item.representedObject = mode
            item.state = mode == actions.mode() ? .on : .off
            menu.addItem(item)
        }
        addModelUpgrade(to: menu)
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

    private func addModelUpgrade(to menu: NSMenu) {
        switch actions.modelUpgrade() {
        case .notNeeded:
            break
        case .downloading(let progress):
            let percent = progress.formatted(.percent.precision(.fractionLength(0)))
            menu.addItem(note("Downloading \(actions.mode().title) mode: \(percent)"))
        case .offered:
            menu.addItem(downloadEntry(nil))
        case .waitingForConnection:
            menu.addItem(downloadEntry("Waiting for a Wi-Fi or wired connection"))
        case .failed(let reason):
            menu.addItem(downloadEntry(reason))
        }
    }

    private func downloadEntry(_ detail: String?) -> NSMenuItem {
        let mode = actions.mode()
        let size = SpeechModel.of(mode).size.formatted(.byteCount(style: .file))
        let item = entry("Download \(mode.title) Mode (\(size))", #selector(downloadModel))
        item.subtitle = detail
        return item
    }

    /// A line that only says something.
    private func note(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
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
    @objc private func downloadModel() { actions.downloadModel() }
    @objc private func chooseMode(_ item: NSMenuItem) {
        guard let mode = item.representedObject as? DictationMode else { return }
        actions.chooseMode(mode)
    }
    @objc private func openSetup() { actions.openSetup() }
    @objc private func openHistory() { actions.openHistory() }
    @objc private func openSettings() { actions.openSettings() }
}
