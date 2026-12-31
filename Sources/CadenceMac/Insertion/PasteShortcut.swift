@preconcurrency import Carbon.HIToolbox
import AppKit
import CoreGraphics
import Foundation

/// Presses Command-V on the user's behalf.
enum PasteShortcut {
    /// Travels with the key press, so that Cadence can tell it from the person's typing.
    private static let mark: Int64 = 0x43_61_64_65_6E_63_65  // "Cadence"

    static func isOwn(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUserData) == mark
    }

    /// Returns false if macOS refused to create the key press.
    static func press(key: CGKeyCode) -> Bool {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return false }
        // Set outright, so a key the user still holds does not change the shortcut.
        // Letting go puts back what is really held down. Otherwise macOS believes that
        // Command is still down, and takes the Esc that cancels for Command-Esc.
        let held = CGEventSource.flagsState(.combinedSessionState)
        down.flags = .maskCommand
        up.flags = held
        for event in [down, up] { event.setIntegerValueField(.eventSourceUserData, value: mark) }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    /// The key that types "v" together with Command. It is not in the same place
    /// on every keyboard layout, Dvorak for example.
    @MainActor
    static func currentKey() -> CGKeyCode {
        let usual = CGKeyCode(kVK_ANSI_V)
        guard let layout = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let property = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData)
        else { return usual }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        // Try the usual key first, then all others.
        return ([usual] + (0..<128)).first { types("v", $0, in: data) } ?? usual
    }

    private static func types(_ character: Character, _ key: CGKeyCode, in layout: Data) -> Bool {
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = layout.withUnsafeBytes { bytes -> OSStatus in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                layout, key, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8) & 0xFF,
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys,
                characters.count, &length, &characters)
        }
        return status == noErr
            && String(utf16CodeUnits: characters, count: length).lowercased() == String(character)
    }
}
