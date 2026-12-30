import CadenceCore

/// What another app says about the place that has the keyboard.
struct FocusedField: Sendable, Equatable {
    /// How much text there is and where the cursor is. Comparing it before and
    /// after shows whether an insertion really happened.
    struct Content: Sendable, Equatable {
        var length: Int?
        var selection: Range<Int>?

        var isReadable: Bool { length != nil || selection != nil }
    }

    var role: String?
    var subrole: String?
    var canSetSelectedText = false
    var content = Content()
}

/// Decides how to insert text, one step at a time.
///
/// The hard part is that apps are not always truthful: Chromium-based apps say
/// "done" and do nothing. Two rules follow from that. Success is only believed
/// when the field changed, and text is never sent a second time while the first
/// attempt could still arrive.
enum InsertionRules {
    enum Step: Equatable {
        /// Hand the text over through Accessibility, leaving the clipboard alone.
        case setSelectedText
        case paste
        case stop(InsertionFailure)
    }

    /// How the app answered when it was handed the text.
    enum Answer { case accepted, refused, none }

    enum Outcome: Equatable {
        case inserted
        case paste
        case stop(InsertionFailure)
    }

    static func firstStep(
        for field: FocusedField?, isSecureInputOn: Bool, appIgnoresAccessibility: Bool
    ) -> Step {
        // Never type into a password field. While secure input is on, some
        // password field somewhere is protected, even if we cannot see it.
        if isSecureInputOn || field?.subrole == "AXSecureTextField" { return .stop(.rejectedByApp) }

        // Many apps with perfectly good text fields describe them badly or not
        // at all, so anything unknown gets the benefit of the doubt.
        guard let field else { return .paste }
        if let role = field.role, notEditable.contains(role), !field.canSetSelectedText {
            return .stop(.noTextField)
        }
        // Without a way to check the result, a "done" would have to be trusted.
        guard field.canSetSelectedText, field.content.isReadable, !appIgnoresAccessibility else {
            return .paste
        }
        return .setSelectedText
    }

    static func afterSetting(_ answer: Answer, contentChanged: Bool) -> Outcome {
        // Any change counts, even an unexpected one: the app may have shortened
        // or corrected the text, and pasting it as well would insert it twice.
        if contentChanged { return .inserted }
        return switch answer {
        case .accepted, .refused: .paste
        // The app is busy and may still act on the request later.
        case .none: .stop(.rejectedByApp)
        }
    }

    /// Nothing confirms that a paste arrived, so it is assumed to have worked
    /// unless the field is visibly unchanged and never claimed to be editable.
    static func shouldCheckPaste(into field: FocusedField?) -> Bool {
        guard let field else { return false }
        return !field.canSetSelectedText && field.content.isReadable
    }

    /// Things that can have the keyboard but never take text. Tables are left
    /// out on purpose, because spreadsheets describe their cells that way.
    private static let notEditable: Set<String> = [
        "AXButton", "AXCheckBox", "AXDisclosureTriangle", "AXDockItem", "AXImage", "AXLink",
        "AXList", "AXMenu", "AXMenuBar", "AXMenuBarItem", "AXMenuButton", "AXMenuItem",
        "AXOutline", "AXPopUpButton", "AXRadioButton", "AXRadioGroup", "AXSlider",
        "AXStaticText", "AXTabGroup", "AXToolbar",
    ]
}
