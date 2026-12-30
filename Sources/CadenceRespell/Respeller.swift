/// Fixes the spelling of names and brands in a finished transcript.
///
/// The speech model mishears ordinary words confidently, and feeding it a list
/// of names makes it worse: a measured attempt at a dictionary as an initial
/// prompt cost 1.62 points of word error rate and 580 ms. So this runs after
/// the model, on the text, with no help from it: it sounds the words out,
/// finds names that sound the same, and only writes one when the sentence shows
/// the name is meant.
///
/// ```swift
/// let respeller = Respeller(lexicon: try Lexicon.bundled())
/// let text = respeller.respell("clawed code wrote this")
/// // "Claude Code wrote this"
/// ```
///
/// The app calls it from `VocabularyStore`, after the personal dictionary and
/// before snippets, so that the person's own spelling wins and a snippet's text
/// is never touched.
///
/// The module is pure Swift: no AppKit, no network, no Mac-only API, so the
/// same behaviour is tested on Linux and on a Mac.
public struct Respeller: Sendable {
    /// What the app knows about the person's screen, when it knows anything.
    ///
    public struct Context: Sendable, Equatable {
        /// Words visible in the window in front, taken as plain terms. A name
        /// from this set needs no help from the sentence to be written.
        public var harvested: Set<String>

        /// The app in front, such as "Terminal" or "Xcode".
        public var appName: String?

        /// Leaves "docker" and "react" as they are: in code, case has a meaning.
        var keepsCase: Bool

        /// The words of the person's own spellings, in lowercase letters only.
        /// Text that already uses one is never respelled.
        var kept: Set<String>

        /// - Parameter keeping: spellings the person chose, which outrank ours.
        public init(
            harvested: Set<String> = [], appName: String? = nil, keeping: [String] = [],
            keepsCase: Bool = false
        ) {
            self.keepsCase = keepsCase
            self.harvested = harvested
            self.appName = appName
            kept = Set(keeping.flatMap { SpokenText.split($0).units.map(\.letters) })
        }

        public static let empty = Context()
    }

    public let lexicon: Lexicon

    public init(lexicon: Lexicon) {
        self.lexicon = lexicon
    }

    /// Returns the text with any name it is sure of spelled as the name list
    /// wants, and everything else untouched.
    ///
    /// Calling it twice gives the same result as calling it once. It never adds
    /// a word, and a name that is spelled out across several words ("tale
    /// scale") keeps everything it said: only the spelling changes.
    public func respell(_ text: String, in context: Context = .empty) -> String {
        let spoken = SpokenText.split(text)
        guard !spoken.units.isEmpty else { return text }

        let guardRules = ContextGuard(lexicon: lexicon, context: context, text: spoken)
        var output = ""
        var index = 0
        while index < spoken.units.count {
            let unit = spoken.units[index]
            output += unit.gap
            if let match = guardRules.match(at: index) {
                let last = spoken.units[index + match.length - 1]
                output += match.spelling + last.possessive
                index += match.length
            } else {
                output += unit.text
                index += 1
            }
        }
        return output + spoken.trailing
    }
}
