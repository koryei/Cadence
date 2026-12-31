import Foundation

/// A word Cadence wrote, and what the person made of it.
public struct Correction: Hashable, Sendable {
    public let heard: String
    public let written: String
    /// The word that was heard is a known name, such as "Paris". Someone may mean
    /// it next time, so one correction is not enough.
    public let needsRepeat: Bool
}

/// What a dictionary knows about a word.
enum WordKind {
    case everyday
    /// Known only with a capital, such as "Paris".
    case name
    case unknown
}

/// Decides which edits show that a name was misheard.
///
/// People edit for many reasons, and a wrong lesson damages every later
/// dictation. So everything here refuses unless the evidence is clear, and an
/// everyday word is never replaced or learned.
enum CorrectionRules {
    private static let mostChanges = 2
    private static let mostWordsHeard = 3
    private static let longestWord = 30

    static func corrections(
        from inserted: String, to edited: String,
        isKnownName: (String) -> Bool = { _ in false }, kind: (String) -> WordKind
    ) -> [Correction] {
        let changes = Changes(from: inserted, to: edited)
        // More than that is rewriting, not correcting.
        guard changes.replaced.count <= mostChanges else { return [] }
        return changes.replaced.compactMap { old, new in
            guard old.count <= mostWordsHeard, new.count == 1 else { return nil }
            return correction(from: old, to: new[0], isKnownName: isKnownName, kind: kind)
        }
    }

    /// False once the text was sent, deleted or rewritten.
    static func isStillThere(_ inserted: String, in edited: String) -> Bool {
        let changes = Changes(from: inserted, to: edited)
        // Someone who dictated only a name has nothing else that could stay.
        if changes.unchanged == 0, changes.total == 1 { return changes.newTotal == 1 }
        return changes.unchanged > 0 && changes.unchanged * 2 >= changes.total
    }

    /// Whether every word is still there and only new ones were added.
    static func isKept(_ earlier: String, in text: String) -> Bool {
        let changes = Changes(from: earlier, to: text)
        return changes.unchanged == changes.total
    }

    private static func correction(
        from old: [String], to written: String, isKnownName: (String) -> Bool,
        kind: (String) -> WordKind
    ) -> Correction? {
        let heardLetters = letters(old.joined())
        let writtenLetters = letters(written)
        guard heardLetters.count >= 3, writtenLetters.count >= 3, written.count <= longestWord,
            old.joined().allSatisfy({ $0.isLetter || "'’-".contains($0) }),
            // Leaves out ".NET" and "C++", whose marks look like punctuation.
            let first = written.first, let last = written.last,
            first.isLetter || first.isNumber, last.isLetter || last.isNumber,
            written.allSatisfy({ $0.isLetter || $0.isNumber || ".-_'’".contains($0) }),
            // A different name altogether is a change of mind, not a mishearing.
            2 * distance(heardLetters, writtenLetters)
                <= max(heardLetters.count, writtenLetters.count)
                || isMangledName(old, heardLetters, written, writtenLetters, kind: kind),
            // Many names are in the dictionary as words: to whop is to beat.
            kind(written) != .everyday || isKnownName(written)
        else { return nil }

        var needsRepeat = false
        if old.count == 1 {
            switch kind(old[0]) {
            case .everyday: return nil
            case .name: needsRepeat = heardLetters != writtenLetters
            case .unknown: break
            }
        } else if heardLetters != writtenLetters, old.allSatisfy({ kind($0) == .everyday }) {
            // "tail scale" can only be Tailscale. "their mall" may be meant.
            return nil
        }
        return Correction(
            heard: old.joined(separator: " "), written: written, needsRepeat: needsRepeat)
    }

    private static func letters(_ text: String) -> [Character] {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// An unusual name can come out with hardly a letter in common, as when "Koryei"
    /// becomes "coriene". That is only believed if the dictionary knows neither of
    /// the two and they are close in sound. If it knows what was heard, as with
    /// "Corinne", someone may have meant another person.
    ///
    /// Two real names that the dictionary does not know can still pass, such as
    /// "Cyra" and "Kiera". Among 48,828 pairs of real names this lets through 11
    /// that the rule for spelling does not. Changing the word back undoes it.
    private static func isMangledName(
        _ old: [String], _ heard: [Character], _ written: String, _ writtenLetters: [Character],
        kind: (String) -> WordKind
    ) -> Bool {
        let first = sounds(heard)
        let second = sounds(writtenLetters)
        return first.first == second.first
            && 3 * distance(first, second) < max(first.count, second.count)
            && ([written] + old).allSatisfy { kind($0) == .unknown }
    }

    /// Without accents, and with one letter for "c" and "k" and for "i" and "y".
    private static func sounds(_ letters: [Character]) -> [Character] {
        String(letters).folding(options: .diacriticInsensitive, locale: nil).map {
            $0 == "c" ? "k" : $0 == "y" ? "i" : $0
        }
    }

    /// How many letters must be added, dropped or swapped to get from one to the
    /// other.
    private static func distance(_ first: [Character], _ second: [Character]) -> Int {
        var row = Array(0...second.count)
        for (i, a) in first.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, b) in second.enumerated() {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, diagonal + (a == b ? 0 : 1))
                diagonal = above
            }
        }
        return row[second.count]
    }
}

/// The words that differ between two versions of a text.
private struct Changes {
    /// Neighbouring words that were replaced, with their replacement. Words that
    /// were only added or only deleted are left out.
    var replaced: [(old: [String], new: [String])] = []
    let unchanged: Int
    let total: Int
    let newTotal: Int

    init(from before: String, to after: String) {
        let old = Self.words(before)
        let new = Self.words(after)
        var removed: Set<Int> = []
        var added: Set<Int> = []
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }
        total = old.count
        newTotal = new.count
        unchanged = old.count - removed.count

        var i = 0
        var j = 0
        while i < old.count || j < new.count {
            let (oldStart, newStart) = (i, j)
            while removed.contains(i) { i += 1 }
            while added.contains(j) { j += 1 }
            if i > oldStart, j > newStart {
                replaced.append((Array(old[oldStart..<i]), Array(new[newStart..<j])))
            }
            // Step over the unchanged word that ended the run.
            i += 1
            j += 1
        }
    }

    /// Without the punctuation around them, so that adding a comma is no change.
    private static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).compactMap { part in
            var word = part.drop { "\"'“‘([".contains($0) }
            while let last = word.last, ".,!?;:…\"'”’)]".contains(last) { word.removeLast() }
            for ending in ["'s", "’s"] where word.hasSuffix(ending) { word.removeLast(2) }
            return word.isEmpty ? nil : String(word)
        }
    }
}

/// Follows a text while someone edits it, and tells a finished edit from a word
/// that is only half typed.
struct CorrectionWatch {
    /// Looks that must agree before an edit counts as finished.
    private static let looksToSettle = 3

    let inserted: String
    private var latest: String?
    private var looks = 0
    /// The last version that stayed the same for a while.
    private(set) var settled: String?

    init(inserted: String) { self.inserted = inserted }

    var isSettled: Bool { looks >= Self.looksToSettle }

    /// Returns false when the text is gone, for example because it was sent. What
    /// had settled before still counts.
    mutating func see(_ text: String) -> Bool {
        if text != latest {
            guard CorrectionRules.isStillThere(inserted, in: text) else { return false }
            latest = text
            looks = 0
            // An edit that was taken back or changed again teaches nothing. Going on
            // with the message leaves it as it is.
            if let settled, !CorrectionRules.isKept(settled, in: text) { self.settled = nil }
        }
        looks += 1
        if isSettled { settled = text }
        return true
    }
}
