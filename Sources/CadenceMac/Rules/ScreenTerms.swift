import Foundation
import Synchronization

/// A name the person can probably see, spelled the way it is on the screen.
public struct ScreenTerm: Sendable, Equatable {
    public enum Source: Sendable { case windowTitle, documentPath, nearbyText, application }

    public let spelling: String
    public let source: Source
    /// Its shape alone marks it as a name, as in "GitHub" or "whisper.blood". If
    /// false it may be an ordinary word, such as "Notes" or "Mark", so a matcher
    /// needs more evidence than the sound.
    public let isDistinctive: Bool
}

/// Respells words that sound like something on the screen.
///
/// This is where a phonetic matcher plugs in. It may change how a word is
/// spelled, never add or drop one. It runs before the personal dictionary, so
/// the person's own spellings have the last word.
public protocol TermMatcher: Sendable {
    func respell(_ transcript: String, using terms: [ScreenTerm]) -> String
}

extension TermMatcher {
    /// The tidying for one dictation, whose terms are still being collected.
    public func cleanUp(
        using terms: TermCollector, then clean: @escaping @Sendable (String) -> String
    ) -> @Sendable (String) -> String {
        { transcript in
            let respelled = respell(transcript, using: terms.finish())
            // Respelling must never make a dictation disappear.
            let isLost = respelled.allSatisfy(\.isWhitespace)
            return clean(isLost ? transcript : respelled)
        }
    }
}

/// Terms arriving while the person speaks. Whoever needs them takes what is
/// there and never waits. They exist only in memory, and only until then.
public final class TermCollector: Sendable {
    private struct State {
        var terms: [ScreenTerm] = []
        var known: Set<String> = []
        var isFinished = false
    }
    private static let limit = 200
    private let state = Mutex(State())

    public init() {}

    /// No more terms are wanted, so reading the screen can stop.
    var isFull: Bool { state.withLock { $0.isFinished || $0.terms.count >= Self.limit } }

    func add(_ terms: [ScreenTerm]) {
        state.withLock { state in
            for term in terms where !state.isFinished && state.terms.count < Self.limit {
                if state.known.insert(term.spelling).inserted { state.terms.append(term) }
            }
        }
    }

    /// Returns what has arrived and forgets it. Later arrivals are dropped.
    public func finish() -> [ScreenTerm] {
        state.withLock { state in
            defer {
                state = State()
                state.isFinished = true
            }
            return state.terms
        }
    }
}

/// Picks the names out of text from the screen.
enum TermRules {
    /// Longer "words", or ones full of digits, are keys, hashes and codes. Those
    /// are never spoken and may be secret.
    private static let longestWord = 30
    private static let mostDigits = 4

    static func terms(in text: String, source: ScreenTerm.Source) -> [ScreenTerm] {
        text.split(whereSeparator: \.isNewline).flatMap { line -> [ScreenTerm] in
            let words = line.split { $0.isWhitespace || separators.contains($0) }
            return words.indices.compactMap { index in
                let word = trimmed(words[index])
                guard isUsable(word) else { return nil }
                let isDistinctive = isDistinctive(word)
                guard isDistinctive || word.first?.isUppercase == true else { return nil }
                // "The meeting" starts with a capital only because it is a
                // sentence. "Siobhan" above a message is a name.
                let startsSentence =
                    index == words.startIndex || words[index - 1].last.map(".!?".contains) == true
                let next = index + 1 < words.endIndex ? words[index + 1].first : nil
                if !isDistinctive, startsSentence, next?.isLowercase == true { return nil }
                return ScreenTerm(spelling: word, source: source, isDistinctive: isDistinctive)
            }
        }
    }

    /// The last folders and the file name. Folder names count in any case,
    /// because a repository is usually written in lowercase.
    static func terms(inDocument address: String) -> [ScreenTerm] {
        // Parsing as a URL leaves out a web page's query, which can hold secrets.
        guard let url = URL(string: address) else { return [] }
        return url.pathComponents.filter { $0 != "/" }.suffix(4).reversed().compactMap { part in
            let name = trimmed(Substring((part as NSString).deletingPathExtension))
            guard isUsable(name), !name.contains(where: \.isWhitespace) else { return nil }
            return ScreenTerm(
                spelling: name, source: .documentPath, isDistinctive: isDistinctive(name))
        }
    }

    static func terms(forApplications fileNames: [String]) -> [ScreenTerm] {
        fileNames.filter { $0.hasSuffix(".app") }.sorted().map { file in
            let name = String(file.dropLast(4))
            return ScreenTerm(
                spelling: name, source: .application,
                isDistinctive: name.contains(" ") || isDistinctive(name))
        }
    }

    private static let separators = Set("/\\|,;:()[]{}<>\"“”…@#=*`")

    private static func trimmed(_ word: Substring) -> String {
        func isEdge(_ character: Character) -> Bool { !character.isLetter && !character.isNumber }
        var word = word.drop(while: isEdge)
        while let last = word.last, isEdge(last) { word.removeLast() }
        return String(word)
    }

    private static func isUsable(_ word: String) -> Bool {
        word.count <= longestWord && word.count(where: \.isLetter) >= 3
            && word.count(where: \.isNumber) <= mostDigits
    }

    /// An inner capital, a digit beside letters, or an inner dot or underscore.
    private static func isDistinctive(_ word: String) -> Bool {
        zip(word, word.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
            || word.contains(where: \.isNumber)
            || word.contains { $0 == "." || $0 == "_" }
    }
}
