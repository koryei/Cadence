// A small window with one text field, standing in for "some other app".
// By default it never takes the keyboard away from whatever the owner is doing.
//
//   --front                  come to the front, because Cadence writes into the
//                            app that is there
//   --report                 say when text became visible, one line of JSON each,
//                            and empty the field when "clear" arrives
//   --refuse-accessibility   do not let other programs set text, so that they
//                            have to paste
import AppKit
import BenchCore

let options = Set(CommandLine.arguments.dropFirst())
let app = NSApplication.shared
app.setActivationPolicy(options.contains("--front") ? .regular : .accessory)

/// Some apps have text fields that other programs can read but not write to.
final class TargetTextView: NSTextView {
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        let setters = [
            #selector(setAccessibilitySelectedText(_:)), #selector(setAccessibilityValue(_:)),
        ]
        if options.contains("--refuse-accessibility"), setters.contains(selector) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

final class Reporter: NSObject, NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard let view = notification.object as? NSTextView else { return }
        view.window?.displayIfNeeded()
        CATransaction.flush()
        let report = TargetReport(visibleAt: Clock.now, text: view.string)
        guard let line = try? JSONEncoder().encode(report) else { return }
        FileHandle.standardOutput.write(line + Data("\n".utf8))
    }
}

let window = NSPanel(
    contentRect: NSRect(x: 40, y: 40, width: 420, height: 160),
    styleMask: options.contains("--front") ? [.titled] : [.titled, .nonactivatingPanel], backing: .buffered,
    defer: false)
window.title = "Cadence benchmark target"
window.hidesOnDeactivate = false
let textView = TargetTextView(frame: window.contentLayoutRect)
textView.autoresizingMask = [.width, .height]
let reporter = Reporter()
if options.contains("--report") { textView.delegate = reporter }
window.contentView = textView
window.makeFirstResponder(textView)
window.orderFrontRegardless()

if options.contains("--front") {
    // Command-V works through the menu, even though nobody opens it.
    let menu = NSMenu(), item = NSMenuItem(), edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    item.submenu = edit
    menu.addItem(NSMenuItem())
    menu.addItem(item)
    app.mainMenu = menu
    DispatchQueue.main.async {
        app.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

FileHandle.standardInput.readabilityHandler = { handle in
    // Quit when the benchmark goes away, so no window is left behind.
    if handle.availableData.isEmpty { exit(0) }
    DispatchQueue.main.async { textView.string = "" }
}
print("ready")
fflush(stdout)
app.run()
