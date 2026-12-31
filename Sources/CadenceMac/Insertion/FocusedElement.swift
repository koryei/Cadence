import ApplicationServices
import Foundation

/// The element that has the keyboard in another app, read through Accessibility.
///
/// Every question is a message to the other app and waits for its answer, so all
/// of them have a short time limit.
struct FocusedElement {
    enum Lookup {
        case found(FocusedElement)
        /// The app says nothing useful, which is common and not an error.
        case unknown
        case notResponding
    }

    static let timeout: Float = 0.4

    let element: AXUIElement

    /// The same for every description of one field.
    var identity: UInt { CFHash(element) }

    static func find(in app: pid_t) -> Lookup {
        let application = AXUIElementCreateApplication(app)
        AXUIElementSetMessagingTimeout(application, timeout)
        let asked = ContinuousClock.now
        var value: CFTypeRef?
        let answer = AXUIElementCopyAttributeValue(
            application, kAXFocusedUIElementAttribute as CFString, &value)
        // Apps without Accessibility give the same error, but at once.
        if answer == .cannotComplete, ContinuousClock.now - asked > .milliseconds(300) {
            return .notResponding
        }
        guard answer == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return .unknown
        }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, timeout)
        return .found(FocusedElement(element: element))
    }

    func describe() -> FocusedField {
        var settable = DarwinBoolean(false)
        let answer = AXUIElementIsAttributeSettable(
            element, kAXSelectedTextAttribute as CFString, &settable)
        return FocusedField(
            role: read(kAXRoleAttribute) as? String,
            subrole: read(kAXSubroleAttribute) as? String,
            canSetSelectedText: answer == .success && settable.boolValue,
            content: content())
    }

    func content() -> FocusedField.Content {
        var selection: Range<Int>?
        if let value = read(kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID() {
            var range = CFRange()
            if AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0,
                range.length >= 0
            {
                selection = range.location..<(range.location + range.length)
            }
        }
        return .init(length: read(kAXNumberOfCharactersAttribute) as? Int, selection: selection)
    }

    /// Counted in UTF-16 units, as Accessibility does.
    func text(in range: Range<Int>) -> String? {
        var bounds = CFRange(location: range.lowerBound, length: range.count)
        guard let wanted = AXValueCreate(.cfRange, &bounds) else { return nil }
        var value: CFTypeRef?
        let answer = AXUIElementCopyParameterizedAttributeValue(
            element, kAXStringForRangeParameterizedAttribute as CFString, wanted, &value)
        return answer == .success ? value as? String : nil
    }

    /// Replaces the selection, or inserts at the cursor if nothing is selected.
    func setSelectedText(_ text: String) -> InsertionRules.Answer {
        let answer = AXUIElementSetAttributeValue(
            element, kAXSelectedTextAttribute as CFString, text as CFString)
        return switch answer {
        case .success: .accepted
        case .cannotComplete: .none
        default: .refused
        }
    }

    private func read(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value
    }
}
