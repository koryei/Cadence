/// How a word sounds, in the form Double Metaphone records it.
///
/// English spelling hides sound: "Claude" and "clawed" share no letters worth
/// trusting but are said the same way. A phonetic key throws the letters away
/// and keeps the sounds, so two spellings of one sound produce one key.
///
/// English also has words with two established pronunciations, such as "either".
/// Double Metaphone records both, as a primary and a secondary key. Two words
/// are treated as sounding alike when any key of one equals any key of the other.
///
/// The key is held as a number rather than a string. A dictation looks up about
/// sixty keys in a 30-word sentence, and making a string for each was most of
/// the cost of the whole pass: a key packs into eight bytes, one per sound, so
/// building one allocates nothing.
public struct PhoneticKey: Hashable, Sendable {
    /// Up to eight sounds, one per byte, pushed to the left with zeros
    /// after them, so reading a key back is one shift per sound.
    let primaryValue: UInt64
    let secondaryValue: UInt64
    /// How many of the eight bytes are used.
    let primarySounds: Int
    let secondarySounds: Int

    /// Takes the sounds packed one per byte from the right, and stores them
    /// from the left, so that reading a key back is one shift per sound and two
    /// keys are equal exactly when what was said is equal.
    init(primaryValue: UInt64, secondaryValue: UInt64, primarySounds: Int, secondarySounds: Int) {
        let first = PhoneticKey.align(primaryValue, primarySounds)
        let second = PhoneticKey.align(secondaryValue, secondarySounds)
        self.primaryValue = first
        self.primarySounds = primarySounds
        // The second pronunciation is only kept when it differs.
        self.secondaryValue = first == second ? 0 : second
        self.secondarySounds = first == second ? 0 : secondarySounds
    }

    private static func align(_ value: UInt64, _ sounds: Int) -> UInt64 {
        sounds == 0 ? 0 : value << (8 * (maximumSounds - sounds))
    }

    public init(primary: String, secondary: String = "") {
        let first = PhoneticKey.pack(primary)
        let second = PhoneticKey.pack(secondary)
        self.init(
            primaryValue: first.value, secondaryValue: second.value,
            primarySounds: first.sounds, secondarySounds: second.sounds)
    }

    /// The most common pronunciation, for example "TL" for "tail".
    public var primary: String { PhoneticKey.text(primaryValue, primarySounds) }

    /// The other pronunciation, or empty when it matches `primary`. "Schmidt" is
    /// primary "XMT" and secondary "SMT", while "Smith" is primary "SM0" and
    /// secondary "XMT", which is how the two are found to collide.
    public var secondary: String { PhoneticKey.text(secondaryValue, secondarySounds) }

    /// Nothing to compare, as for a word with no letters.
    public static let empty = PhoneticKey(primary: "")

    public var isEmpty: Bool { primarySounds == 0 }

    /// The shorter of the two keys. It is the one used to decide whether a match
    /// is distinct enough to be trusted, because a word that is only told apart
    /// by its rarer pronunciation is a weak match.
    public var shortest: Int {
        secondarySounds == 0 ? primarySounds : min(primarySounds, secondarySounds)
    }

    /// Every key this word answers to, for matching.
    var values: [UInt64] {
        secondaryValue == 0 ? [primaryValue] : [primaryValue, secondaryValue]
    }

    // MARK: - Packing

    static let maximumSounds = 8

    static func pack(_ text: String) -> (value: UInt64, sounds: Int) {
        var value: UInt64 = 0
        var sounds = 0
        for sound in text.utf8 where sounds < maximumSounds {
            value = value << 8 | UInt64(sound)
            sounds += 1
        }
        return (value, sounds)
    }

    static func text(_ value: UInt64, _ sounds: Int) -> String {
        guard sounds > 0 else { return "" }
        let bytes = (0..<sounds).map { UInt8(truncatingIfNeeded: value >> (8 * (maximumSounds - 1 - $0))) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
