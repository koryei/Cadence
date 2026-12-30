// A small window with one text field, standing in for "some other app".
// It never takes the keyboard away from whatever the owner is doing.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let window = NSPanel(
    contentRect: NSRect(x: 40, y: 40, width: 420, height: 160),
    styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
window.title = "Cadence benchmark target"
let textView = NSTextView(frame: window.contentLayoutRect)
textView.autoresizingMask = [.width, .height]
window.contentView = textView
window.makeFirstResponder(textView)
window.orderFrontRegardless()

// Quit when the benchmark goes away, so no window is left behind.
FileHandle.standardInput.readabilityHandler = { handle in
    if handle.availableData.isEmpty { exit(0) }
}
print("ready")
fflush(stdout)
app.run()
