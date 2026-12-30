import ApplicationServices
import BenchCore
import Foundation

/// Reads the text field the person left in focus, through the Accessibility API.
///
/// The app is asked for its focused element on every reading rather than once,
/// because an app may replace the field between clips. A slow app can hold a
/// reading for up to a second, which is why the time of the reading is taken
/// after it returns and not before.
struct TextField {
    private let app: AXUIElement

    init(pid: pid_t) {
        app = AXUIElementCreateApplication(pid)
        // Without this a stuck app can block a reading for six seconds, which
        // would be counted as the app being slow when it was only unresponsive.
        _ = AXUIElementSetMessagingTimeout(app, 1)
    }

    /// What the field holds now, or nil when the focused thing is not a text
    /// this program can read.
    func text() -> String? {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
            let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID()
        else { return nil }
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element as! AXUIElement, kAXValueAttribute as CFString, &raw) == .success
        else { return nil }
        return raw as? String
    }

    /// Waits until the field holds something other than `before`, and says when
    /// it first did.
    func waitForChange(from before: String, within seconds: Double) -> (text: String, at: Moment)? {
        let deadline = Clock.now + Moment(seconds * 1_000_000_000)
        while Clock.now < deadline {
            if let now = text(), now != before { return (now, Clock.now) }
            usleep(5_000)
        }
        return nil
    }
}
