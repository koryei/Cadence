/// How text should look in the app it is going to.
public enum WritingStyle: String, Codable, Sendable, CaseIterable {
    /// Sentences, figures and lists: right almost everywhere.
    case plain
    /// Case and symbols stay as they were heard, because both mean something.
    case code
    /// Like code. A line break would run the command, so none is ever written.
    case terminal
    /// The greeting and the sign-off stand on lines of their own.
    case email
    /// One short message goes without its full stop.
    case casual

    public var isCode: Bool { self == .code || self == .terminal }
}

extension TranscriptFormatter {
    /// The last touch for one style. Call it once, after names are spelled right.
    ///
    /// - Parameter startsLowercase: for `casual` only.
    public static func finish(
        _ text: String, style: WritingStyle, startsLowercase: Bool = false
    ) -> String {
        guard style != .plain else { return text }
        var fragments = Fragment.split(text)
        guard !fragments.isEmpty else { return text }
        switch style {
        case .plain: break
        case .code: Commands.repairTerms(in: &fragments)
        case .terminal:
            Commands.repairTerms(in: &fragments)
            Commands.writeAsCommand(&fragments)
        case .email: EmailLayout.apply(to: &fragments)
        case .casual: CasualMessage.apply(to: &fragments, startsLowercase: startsLowercase)
        }
        return Fragment.join(fragments)
    }
}
