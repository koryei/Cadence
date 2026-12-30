import CadenceCore

/// The keys that can be used for dictation.
///
/// Only modifier keys are offered. They type nothing by themselves, so holding
/// one down cannot fill a document with repeated letters.
public enum HotkeyChoice: String, Codable, Sendable, CaseIterable, Identifiable {
    case rightOption, rightCommand, rightControl, globe

    public var id: Self { self }

    public var title: String {
        switch self {
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        case .rightControl: "Right Control"
        case .globe: "Globe (fn)"
        }
    }

    public var symbol: String {
        switch self {
        case .rightOption: "⌥"
        case .rightCommand: "⌘"
        case .rightControl: "⌃"
        case .globe: "fn"
        }
    }

    var key: ModifierKey {
        switch self {
        case .rightOption: .rightOption
        case .rightCommand: .rightCommand
        case .rightControl: .rightControl
        case .globe: .globe
        }
    }

    /// Translates a change of modifier keys, as macOS reports it.
    ///
    /// - Parameters:
    ///   - keyCode: the key that changed
    ///   - flags: all modifiers that are down afterwards
    func event(keyCode: UInt16, flags: UInt) -> HotkeyGesture.Event? {
        guard let changed = ModifierKey(rawValue: keyCode) else { return nil }
        let isDown = flags & changed.mask != 0
        guard changed == key else { return isDown ? .otherKey : nil }
        guard isDown else { return .up }
        // With another modifier already down, this is a shortcut and not speech.
        let others = ModifierKey.allCases.filter { $0 != key }
        return others.contains { flags & $0.mask != 0 } ? .otherKey : .down
    }
}

/// Every modifier key except Caps Lock, by its key code.
enum ModifierKey: UInt16, CaseIterable {
    case leftCommand = 55
    case rightCommand = 54
    case leftShift = 56
    case rightShift = 60
    case leftOption = 58
    case rightOption = 61
    case leftControl = 59
    case rightControl = 62
    case globe = 63

    /// The bit macOS sets while this key is down. Unlike the usual modifier
    /// flags, these tell the left and right keys apart (`NX_DEVICE…KEYMASK` in
    /// `IOLLEvent.h`). Globe has only one key, so its usual flag is enough.
    var mask: UInt {
        switch self {
        case .leftControl: 0x1
        case .leftShift: 0x2
        case .rightShift: 0x4
        case .leftCommand: 0x8
        case .rightCommand: 0x10
        case .leftOption: 0x20
        case .rightOption: 0x40
        case .rightControl: 0x2000
        case .globe: 0x80_0000
        }
    }
}
