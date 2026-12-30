import BenchCore
import CoreGraphics
import Foundation

/// Presses and releases the dictation key with synthetic events.
///
/// Modifier keys are pressed as keys of their own before the main key, exactly
/// as a keyboard would, so an app that watches for a flags change sees one. The
/// hotkey is held for as long as the clip plays, which is what a talk key is
/// for; a toggle app is pressed, played, and pressed again.
struct DictationKey {
    let hotkey: RivalHotkey

    func press() throws {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw BenchError("macOS would not make an event source, so the key cannot be pressed")
        }
        // Remembered before anything is sent, so a failure halfway through is
        // still let go of when the program exits.
        HeldKey.remember(hotkey.heldKeys.map(\.virtualCode) + [hotkey.key.virtualCode])
        var flags: UInt = 0
        for held in hotkey.heldKeys {
            flags |= held.flag
            try send(held.virtualCode, down: true, flags: flags, from: source)
        }
        try send(hotkey.key.virtualCode, down: true, flags: hotkey.flags, from: source)
    }

    func release() throws {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw BenchError("macOS would not make an event source, so the key cannot be released")
        }
        // Releasing a modifier key clears its flag, so the event says so.
        // Releasing an ordinary key leaves the modifiers held until their own
        // key-up events go out.
        try send(
            hotkey.key.virtualCode, down: false, flags: hotkey.key.isModifier ? 0 : hotkey.flags, from: source)
        var remaining = hotkey.flags
        for held in hotkey.heldKeys.reversed() {
            remaining &= ~held.flag
            try send(held.virtualCode, down: false, flags: remaining, from: source)
        }
        HeldKey.forget()
    }

    /// A press and release for apps that start on one and stop on the next.
    func tap() throws {
        try press()
        try release()
    }

    private func send(_ code: UInt16, down: Bool, flags: UInt, from source: CGEventSource) throws {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else {
            throw BenchError("macOS would not make a key event for \(hotkey.name)")
        }
        event.flags = CGEventFlags(rawValue: UInt64(flags))
        event.post(tap: .cghidEventTap)
    }
}
