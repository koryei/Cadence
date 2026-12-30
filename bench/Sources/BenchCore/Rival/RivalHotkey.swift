import Foundation

/// A key on a Mac keyboard, by name and by the code macOS gives it.
///
/// The codes are data, not a framework: they are the same on every Mac. Keeping
/// them here means the config is checked on Linux too, where the rest of the
/// tool's Mac half cannot run.
public struct RivalKey: Sendable, Equatable {
    /// As written in the config, for example "d" or "right-option".
    public let name: String
    /// The number macOS uses for this key in an event.
    public let virtualCode: UInt16
    /// The flags macOS sets while this key is held. Zero for an ordinary key.
    public let modifierFlag: UInt

    public var isModifier: Bool { modifierFlag != 0 }
}

/// A modifier that is pressed before the key, and the flag it sets.
public struct RivalHeldKey: Sendable, Equatable, Codable {
    public let virtualCode: UInt16
    public let flag: UInt

    public init(virtualCode: UInt16, flag: UInt) {
        self.virtualCode = virtualCode
        self.flag = flag
    }
}

/// A key or key combination to press, as written in the config.
///
///     "fn"              the Globe key, held on its own
///     "right-option"    the right Option key, held on its own
///     "cmd+shift+d"     a combination, held until the sound has played
public struct RivalHotkey: Sendable, Equatable, Codable {
    /// The key that is pressed. A modifier key when the hotkey is one key held
    /// on its own.
    public let key: RivalKey
    /// Flags macOS reports while the other keys are held. Empty for a plain key.
    public let flags: UInt
    /// The modifier keys to press and hold before the key. Empty when the
    /// hotkey is a modifier key on its own.
    public let heldKeys: [RivalHeldKey]
    /// How to write it back: "cmd+shift+d", "fn".
    public let name: String

    public init(_ text: String) throws {
        let words = text.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !words.isEmpty, words.allSatisfy({ !$0.isEmpty }), let last = words.last else {
            throw BenchError("\"\(text)\" is not a key combination")
        }
        var flags: UInt = 0
        var held: [RivalHeldKey] = []
        var written: [String] = []
        for word in words.dropLast() {
            guard let modifier = RivalKey.modifiers[word] else {
                throw BenchError(
                    "\"\(word)\" in \"\(text)\" is not a modifier. Only the last part of a combination can be an ordinary key, as in cmd+d")
            }
            flags |= modifier.flag
            held.append(RivalHeldKey(virtualCode: modifier.code, flag: modifier.flag))
            written.append(modifier.name)
        }
        guard let key = RivalKey.keys[last] else {
            throw BenchError("\"\(text)\": this tool does not know a key called \"\(last)\"")
        }
        if key.isModifier {
            // A modifier with other keys in front of it would be a shortcut for
            // something else on a real keyboard, so refuse rather than guess.
            guard words.count == 1 else {
                throw BenchError("\"\(text)\" puts other keys in front of the modifier key \(key.name)")
            }
            flags |= key.modifierFlag
        }
        self.key = key
        self.flags = flags
        self.heldKeys = held
        name = (written + [key.name]).joined(separator: "+")
    }

    public init(from decoder: any Decoder) throws {
        try self.init(try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}

extension RivalKey {
    /// A modifier key, with the code to press and the flags macOS sets.
    private static func modifier(_ name: String, _ code: UInt16, _ flag: UInt) -> RivalKey {
        RivalKey(name: name, virtualCode: code, modifierFlag: flag)
    }

    /// Flags are both the general one every app checks and the left-or-right
    /// one macOS adds, which is how a hotkey can tell the two Option keys apart.
    private static let commandFlag: UInt = 0x10_0000 | 0x8
    private static let shiftFlag: UInt = 0x2_0000 | 0x2
    private static let optionFlag: UInt = 0x8_0000 | 0x20
    private static let controlFlag: UInt = 0x4_0000 | 0x1

    static let keys: [String: RivalKey] = {
        var keys: [String: RivalKey] = [:]
        let letters: [String: UInt16] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
            "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35,
            "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
        ]
        let digits: [String: UInt16] = ["1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29]
        for (name, code) in letters.merging(digits, uniquingKeysWith: { letter, _ in letter }) {
            keys[name] = RivalKey(name: name, virtualCode: code, modifierFlag: 0)
        }
        let others: [String: UInt16] = [
            "space": 49, "return": 36, "enter": 76, "tab": 48, "escape": 53, "esc": 53,
            "delete": 51, "backspace": 51, "forward-delete": 117, "home": 115, "end": 119,
            "page-up": 116, "page-down": 121, "left-arrow": 123, "right-arrow": 124,
            "down-arrow": 125, "up-arrow": 126,
        ]
        for (name, code) in others {
            keys[name] = RivalKey(name: name, virtualCode: code, modifierFlag: 0)
        }
        let functionKeys: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        for (index, code) in functionKeys.enumerated() {
            let name = "f\(index + 1)"
            keys[name] = RivalKey(name: name, virtualCode: code, modifierFlag: 0)
        }
        let modifiers: [RivalKey] = [
            modifier("fn", 63, 0x80_0000),
            modifier("left-control", 59, controlFlag),
            modifier("right-control", 62, 0x2000 | 0x4_0000),
            modifier("left-shift", 56, shiftFlag),
            modifier("right-shift", 60, 0x4 | 0x2_0000),
            modifier("left-cmd", 55, commandFlag),
            modifier("right-cmd", 54, 0x10 | 0x10_0000),
            modifier("left-option", 58, optionFlag),
            modifier("right-option", 61, 0x40 | 0x8_0000),
        ]
        for key in modifiers { keys[key.name] = key }
        return keys
    }()

    /// Words that may go in front of the key, by how they may be written.
    static let modifiers: [String: (name: String, flag: UInt, code: UInt16)] = {
        var modifiers: [String: (name: String, flag: UInt, code: UInt16)] = [:]
        let table: [(name: String, flag: UInt, code: UInt16, words: [String])] = [
            ("fn", 0x80_0000, 63, ["fn", "function", "globe"]),
            ("ctrl", 0x4_0000 | 0x1, 59, ["ctrl", "control"]),
            ("opt", 0x8_0000 | 0x20, 58, ["opt", "option", "alt"]),
            ("shift", 0x2_0000 | 0x2, 56, ["shift"]),
            ("cmd", 0x10_0000 | 0x8, 55, ["cmd", "command", "meta"]),
        ]
        for entry in table {
            for word in entry.words {
                modifiers[word] = (name: entry.name, flag: entry.flag, code: entry.code)
            }
        }
        return modifiers
    }()
}
