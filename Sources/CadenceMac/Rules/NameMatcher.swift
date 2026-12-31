import CadenceRespell

/// Connects the list of known names to what is on the screen.
///
/// A name on the screen only counts as evidence for a name in the list. It never
/// becomes a new entry: with "ScreenReader" in a window title, "screen reader"
/// would turn into "ScreenReader" in every sentence.
public struct NameMatcher: TermMatcher {
    private let respeller: Respeller
    private let names: Set<String>

    /// - Throws: only if the list itself is broken, which a test rules out.
    public init() throws {
        let lexicon = try Lexicon.bundled()
        respeller = Respeller(lexicon: lexicon)
        names = Set(lexicon.entries.map(\.spelling))
    }

    /// Whether this is exactly how a name in the list is spelled.
    public func knows(_ spelling: String) -> Bool { names.contains(spelling) }

    public func respell(
        _ text: String, using terms: [ScreenTerm], keeping spellings: [String], keepsCase: Bool
    ) -> String {
        // An installed app says little about this sentence. Having Slack does not
        // make every "slack" a name.
        let visible = terms.filter { $0.source != .application }.map(\.spelling)
        return respeller.respell(
            text, in: .init(harvested: Set(visible), keeping: spellings, keepsCase: keepsCase))
    }
}
