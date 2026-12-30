import AppKit
import ApplicationServices
import BenchCore

/// Somewhere a transcript can be inserted and read back.
@MainActor
protocol TextDestination {
    /// Plain description for the results file.
    var summary: String { get }
    func clear() throws
    func insert(_ text: String) throws
    func currentText() throws -> String
}

extension TextDestination {
    /// Inserts the text, then waits until all of it can be read back.
    func insertAndConfirm(_ text: String) throws {
        try insert(text)
        let deadline = Date().addingTimeInterval(5)
        while try currentText() != text {
            if Date() > deadline { throw BenchError("the inserted text never became readable") }
        }
    }
}

/// Inserts into a separate program through macOS Accessibility, as Cadence will.
struct AccessibilityDestination: TextDestination {
    let summary = "another program's text field, through Accessibility"
    private let targetApp: Process
    private let field: AXUIElement

    init(targetProgram: URL) throws {
        targetApp = Process()
        targetApp.executableURL = targetProgram
        // The target quits by itself when this pipe closes.
        targetApp.standardInput = Pipe()
        let ready = Pipe()
        targetApp.standardOutput = ready
        try targetApp.run()
        guard !ready.fileHandleForReading.availableData.isEmpty else { throw BenchError("the target did not start") }

        let app = AXUIElementCreateApplication(targetApp.processIdentifier)
        let deadline = Date().addingTimeInterval(5)
        var found: AXUIElement?
        while found == nil && Date() < deadline {
            found = Self.textArea(inside: app)
            if found == nil { Thread.sleep(forTimeInterval: 0.05) }
        }
        guard let found else {
            targetApp.terminate()
            throw BenchError("cannot find the target's text field")
        }
        field = found
    }

    func clear() throws { try set(kAXValueAttribute, to: "") }

    func insert(_ text: String) throws { try set(kAXSelectedTextAttribute, to: text) }

    func currentText() throws -> String { Self.attribute(kAXValueAttribute, of: field) as? String ?? "" }

    private func set(_ name: String, to text: String) throws {
        let code = AXUIElementSetAttributeValue(field, name as CFString, text as CFString)
        guard code == .success else { throw BenchError("Accessibility refused to set \(name): code \(code.rawValue)") }
    }

    private static func textArea(inside element: AXUIElement) -> AXUIElement? {
        if attribute(kAXRoleAttribute, of: element) as? String == kAXTextAreaRole { return element }
        let children = attribute(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? []
        return children.lazy.compactMap { textArea(inside: $0) }.first
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }
}

/// Used when macOS has not already trusted this program for Accessibility.
/// It inserts into the benchmark's own text field, so it does NOT measure
/// insertion into another app.
struct OwnWindowDestination: TextDestination {
    let summary = "the benchmark's own text field (cross-app insertion NOT measured)"
    private let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 160))

    func clear() { textView.string = "" }

    func insert(_ text: String) { textView.insertText(text, replacementRange: textView.selectedRange()) }

    func currentText() -> String { textView.string }
}
