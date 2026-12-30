import Foundation

/// Word error rate: how many words must be changed, added or removed to turn
/// the engine's text into the true transcript, divided by the true word count.
public struct WordErrors: Codable, Equatable, Sendable {
    public let edits: Int
    public let referenceWords: Int

    public init(edits: Int, referenceWords: Int) {
        self.edits = edits
        self.referenceWords = referenceWords
    }

    public var rate: Double { referenceWords == 0 ? 0 : Double(edits) / Double(referenceWords) }
}

public enum WordErrorRate {
    public static func compare(reference: String, hypothesis: String) -> WordErrors {
        let truth = normalisedWords(reference)
        return WordErrors(edits: editDistance(truth, normalisedWords(hypothesis)), referenceWords: truth.count)
    }

    /// Makes two spellings of the same speech comparable:
    /// lower case; hyphens and dashes become spaces; all other punctuation,
    /// apostrophes included, is removed; Mr, Mrs, Dr and St are written out;
    /// whole numbers below one million become words; and the British spelling of
    /// a word is turned into the American one, so that a person's choice of
    /// spelling does not count as a misheard word.
    public static func normalisedWords(_ text: String) -> [String] {
        let separated = text.lowercased()
            // "1,000" is one number, so its comma must not split or join words.
            .replacingOccurrences(of: #"(?<=\d),(?=\d{3})"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[-\u2010-\u2015]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: "", options: .regularExpression)
        return separated.split(whereSeparator: \.isWhitespace).flatMap { expand(String($0)) }
    }

    private static let abbreviations = ["mr": "mister", "mrs": "missus", "dr": "doctor", "st": "saint"]

    private static func expand(_ word: String) -> [String] {
        if let full = abbreviations[word] { return [full] }
        if let number = Int(word), (0..<1_000_000).contains(number) { return spelledOut(number) }
        return [spellingVariants[word] ?? word]
    }

    /// British spellings and the American spelling each is turned into, read
    /// once from `Resources/spelling-variants.txt`.
    ///
    /// A missing file stops the program on purpose: every figure the benchmark
    /// has ever printed would quietly become a slightly different one, and no
    /// reader of a result would be able to tell.
    static let spellingVariants: [String: String] = {
        guard
            let path = Bundle.module.url(forResource: "spelling-variants", withExtension: "txt"),
            let text = try? String(contentsOf: path, encoding: .utf8)
        else {
            fatalError("the spelling variants are missing from the benchmark's resources")
        }
        var table: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            let forms = line.split(separator: "\t")
            if forms.count == 2 { table[String(forms[0])] = String(forms[1]) }
        }
        return table
    }()

    private static let small = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    ]
    private static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    private static func spelledOut(_ number: Int) -> [String] {
        switch number {
        case ..<20: [small[number]]
        case ..<100: [tens[number / 10]] + remainder(number % 10)
        case ..<1000: [small[number / 100], "hundred"] + remainder(number % 100)
        default: spelledOut(number / 1000) + ["thousand"] + remainder(number % 1000)
        }
    }

    private static func remainder(_ number: Int) -> [String] { number == 0 ? [] : spelledOut(number) }

    /// The fewest single-word changes, additions and removals between two lists.
    static func editDistance(_ from: [String], _ to: [String]) -> Int {
        var previous = Array(0...to.count)
        for (row, word) in from.enumerated() {
            var current = [row + 1]
            for (column, other) in to.enumerated() {
                let changed = previous[column] + (word == other ? 0 : 1)
                current.append(min(changed, previous[column + 1] + 1, current[column] + 1))
            }
            previous = current
        }
        return previous[to.count]
    }
}
