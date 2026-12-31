import AppKit
import Carbon.HIToolbox

/// Collects names from around the cursor while the person speaks, and what stands
/// right before it.
///
/// Everything happens on its own queue with a hard time limit, so neither the
/// dictation key nor the inserted text ever waits for another app. Nothing is
/// stored or logged: the text becomes a list of names and the last few words
/// before the cursor, which are dropped after the dictation.
public final class ScreenReader: Sendable {
    private static let timeLimit = Duration.milliseconds(250)
    private let queue = DispatchQueue(label: "Cadence screen terms", qos: .userInitiated)

    public init() {}

    /// Returns at once. Terms arrive in the collector until its owner takes them.
    public func begin() -> TermCollector {
        let collector = TermCollector()
        let deadline = ContinuousClock.now + Self.timeLimit
        Task.detached(priority: .userInitiated) { [queue] in
            let app: pid_t? = await MainActor.run {
                guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
                if let id = front.bundleIdentifier { collector.note(FrontApp(bundleID: id)) }
                return front.processIdentifier
            }
            queue.async {
                // An app cannot safely ask itself from a background queue.
                if let app, app != getpid() {
                    var visit = ScreenVisit(deadline: deadline, collector: collector)
                    visit.read(app)
                }
                collector.add(Self.applicationNames())
            }
        }
        return collector
    }

    static func applicationNames() -> [ScreenTerm] {
        let files = try? FileManager.default.contentsOfDirectory(atPath: "/Applications")
        return TermRules.terms(forApplications: files ?? [])
    }
}

/// One look at the window in front.
private struct ScreenVisit {
    /// Text on each side of the cursor, in UTF-16 units.
    private static let reach = 1_000
    private static let mostElements = 300
    private static let deepest = 12

    let deadline: ContinuousClock.Instant
    let collector: TermCollector
    private var visited = 0
    private var windowFrame: CGRect?

    init(deadline: ContinuousClock.Instant, collector: TermCollector) {
        self.deadline = deadline
        self.collector = collector
    }

    private var hasTime: Bool { ContinuousClock.now < deadline && !collector.isFull }

    mutating func read(_ app: pid_t) {
        guard hasTime, AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return }
        let application = ScreenElement(AXUIElementCreateApplication(app))
        let focus = application.element(kAXFocusedUIElementAttribute)
        // Around a password field, even the window title stays unread.
        if let focus, focus.mayBeSecret { return }

        guard hasTime, let window = application.element(kAXFocusedWindowAttribute) else { return }
        if let title = window.string(kAXTitleAttribute) {
            collector.note(windowTitle: title)
            collector.add(TermRules.terms(in: title, source: .windowTitle))
        }
        if hasTime, let document = window.string(kAXDocumentAttribute) {
            collector.add(TermRules.terms(inDocument: document))
        }
        guard hasTime, let focus else { return }
        if let nearby = focus.textAroundCursor(reach: Self.reach) {
            collector.note(nearby.cursor)
            collector.add(TermRules.terms(in: nearby.text, source: .nearbyText))
        }
        windowFrame = window.frame
        readSurroundings(of: focus)
    }

    /// Works outwards from the cursor, so that the nearest text comes first.
    private mutating func readSurroundings(of focus: ScreenElement) {
        var inner = focus
        for _ in 0..<Self.deepest {
            guard hasTime, let outer = inner.element(kAXParentAttribute),
                let role = outer.string(kAXRoleAttribute), role != kAXApplicationRole
            else { return }
            for child in outer.lastChildren() where !child.isSame(as: inner) {
                read(child, depth: 0)
            }
            if role == kAXWindowRole { return }
            inner = outer
        }
    }

    private mutating func read(_ element: ScreenElement, depth: Int) {
        guard hasTime, visited < Self.mostElements, depth < Self.deepest else { return }
        visited += 1
        // What it is comes first. Its text is only asked for if it is a label, so
        // no other text field is ever read, whether it holds a password or not.
        let (role, frame) = element.roleAndFrame()
        guard let role, isOnScreen(frame) else { return }
        switch role {
        case kAXStaticTextRole:
            add(element.string(kAXValueAttribute))
        case "AXLink", "AXHeading":
            add(element.string(kAXTitleAttribute))
            fallthrough
        case kAXGroupRole, kAXScrollAreaRole, kAXSplitGroupRole, kAXListRole, kAXTableRole,
            kAXOutlineRole, kAXRowRole, kAXCellRole, kAXLayoutAreaRole, "AXWebArea":
            for child in element.lastChildren() { read(child, depth: depth + 1) }
        default:
            return
        }
    }

    private func add(_ text: String?) {
        guard let text else { return }
        collector.add(
            TermRules.terms(in: String(text.prefix(2 * Self.reach)), source: .nearbyText))
    }

    /// Lists also describe the rows that are scrolled out of view.
    private func isOnScreen(_ frame: CGRect?) -> Bool {
        guard let frame, !frame.isEmpty, let windowFrame else { return true }
        return frame.intersects(windowFrame)
    }
}

/// A part of another app's window. Each question waits for that app's answer, so
/// the wait is short.
private struct ScreenElement {
    private static let timeout: Float = 0.05
    /// A long conversation is a list with thousands of rows.
    private static let mostChildren = 40

    private let reference: AXUIElement

    init(_ reference: AXUIElement) {
        self.reference = reference
        AXUIElementSetMessagingTimeout(reference, Self.timeout)
    }

    func isSame(as other: ScreenElement) -> Bool { CFEqual(reference, other.reference) }

    /// Also true when the app does not say what this is.
    var mayBeSecret: Bool {
        guard string(kAXRoleAttribute) != nil else { return true }
        return string(kAXSubroleAttribute) == kAXSecureTextFieldSubrole
            || value("AXProtectedContent") as? Bool == true
    }

    var frame: CGRect? { Self.rectangle(value("AXFrame")) }

    func string(_ attribute: String) -> String? { value(attribute) as? String }

    func element(_ attribute: String) -> ScreenElement? { value(attribute).flatMap(Self.wrap) }

    /// Both in one question, because this is asked of every element.
    func roleAndFrame() -> (role: String?, frame: CGRect?) {
        var answers: CFArray?
        AXUIElementCopyMultipleAttributeValues(
            reference, [kAXRoleAttribute, "AXFrame"] as CFArray,
            AXCopyMultipleAttributeOptions(rawValue: 0), &answers)
        guard let values = answers as? [AnyObject], values.count == 2 else { return (nil, nil) }
        return (values[0] as? String, Self.rectangle(values[1]))
    }

    /// The last ones first: in a conversation those are the newest messages.
    func lastChildren() -> [ScreenElement] {
        var count: CFIndex = 0
        guard
            AXUIElementGetAttributeValueCount(reference, kAXChildrenAttribute as CFString, &count)
                == .success, count > 0
        else { return [] }
        var children: CFArray?
        AXUIElementCopyAttributeValues(
            reference, kAXChildrenAttribute as CFString, max(0, count - Self.mostChildren),
            Self.mostChildren, &children)
        return (children as? [AnyObject] ?? []).reversed().compactMap(Self.wrap)
    }

    func textAroundCursor(reach: Int) -> (text: String, cursor: CursorSnapshot?)? {
        let field = FocusedElement(element: reference)
        let content = field.content()
        guard let length = content.length, let cursor = content.selection?.lowerBound,
            cursor <= length
        else { return nil }
        let start = max(0, cursor - reach)
        guard let text = field.text(in: start..<min(length, cursor + reach)) else { return nil }
        let snapshot = CursorSnapshot(
            field: field.identity, content: content, around: text, from: start)
        return (text, snapshot)
    }

    private func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(reference, attribute as CFString, &value)
        return value
    }

    private static func wrap(_ value: AnyObject) -> ScreenElement? {
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return ScreenElement(value as! AXUIElement)
    }

    private static func rectangle(_ value: AnyObject?) -> CGRect? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rectangle = CGRect.zero
        return AXValueGetValue(value as! AXValue, .cgRect, &rectangle) ? rectangle : nil
    }
}
