import Foundation

/// The names of the person and the people they know, and the rule that writes them
/// right when they were misheard.
///
/// The phonetic key behind the built-in list is no help here. "Koryei" and "corié"
/// both come down to "KR", and so do "car" and "core". So this compares spellings
/// after evening out the letters that sound alike, and relies on one strong fact:
/// what was heard is no English word and no real name we know of. "Corey" and
/// "Korea" are never touched, even if "Koryei" was said.
public struct PersonalNames: Sendable {
    private struct Name: Sendable {
        let spelling: String
        let sounds: [UInt32]
    }

    /// A single letter is most of a shorter name.
    private static let shortestInexact = 5
    private static let shortestName = 3

    private let known: KnownWords
    private let own: [Name]
    /// By first sound, so that thousands of contacts cost next to nothing.
    private let others: [UInt32: [Name]]
    private let spellings: Set<String>

    /// - Parameters:
    ///   - own: what the person is called. These may be misheard more badly, since
    ///     nobody says any name as often as their own.
    ///   - others: the people they know.
    public init(own: [String], others: [String], known: KnownWords) {
        self.known = known
        self.own = Self.names(in: own)
        let people = Self.names(in: others)
        self.others = Dictionary(grouping: people) { $0.sounds[0] }
        spellings = Set((self.own + people).map(\.spelling))
    }

    /// - Parameter kept: the person's own dictionary, which is never changed.
    public func respell(_ text: String, keeping kept: [String] = []) -> String {
        guard !spellings.isEmpty else { return text }
        let spoken = SpokenText.split(text)
        let kept = Set(kept.flatMap { SpokenText.split($0).units.map(\.letters) })
        var result = ""
        for unit in spoken.units {
            let name = kept.contains(unit.letters) ? nil : name(for: unit)
            result += unit.gap + (name.map { $0 + unit.possessive } ?? unit.text)
        }
        return result + spoken.trailing
    }

    private func name(for unit: SpokenText.Unit) -> String? {
        let heard = unit.stem
        guard heard.count >= Self.shortestName, heard.allSatisfy(\.isLetter), !unit.isAllCaps,
            !spellings.contains(heard), !known.contains(heard)
        else { return nil }
        let sounds = Self.sounds(of: heard)
        guard let first = sounds.first else { return nil }

        // "coriene" is two letters from "Koryei", which is one third of it.
        if let name = closest(to: sounds, in: own, where: { 3 * $0 < $1 }) { return name }
        return closest(to: sounds, in: others[first] ?? []) { distance, length in
            distance == 0 || (distance == 1 && length >= Self.shortestInexact)
        }
    }

    /// Nil if two different names are equally close, because either may be meant.
    private func closest(
        to heard: [UInt32], in names: [Name], where isClose: (_ distance: Int, _ length: Int) -> Bool
    ) -> String? {
        var best: (name: String, distance: Int)?
        var isTied = false
        for name in names where name.sounds[0] == heard[0] {
            let length = max(heard.count, name.sounds.count)
            // The difference in length is the least the distance can be.
            guard isClose(abs(heard.count - name.sounds.count), length) else { continue }
            let distance = Self.distance(heard, name.sounds)
            guard isClose(distance, length) else { continue }
            if let current = best, distance >= current.distance {
                if distance == current.distance, name.spelling != current.name { isTied = true }
            } else {
                best = (name.spelling, distance)
                isTied = false
            }
        }
        return isTied ? nil : best?.name
    }

    /// Single names, without initials and without entries typed in one case, whose
    /// capitals nobody has decided on.
    private static func names(in fullNames: [String]) -> [Name] {
        var seen: Set<String> = []
        return fullNames.flatMap { SpokenText.split($0).units }.compactMap { unit in
            let name = unit.stem
            guard name.count >= shortestName, name.allSatisfy(\.isLetter), !unit.isAllCaps,
                name.first?.isUppercase == true, seen.insert(name).inserted
            else { return nil }
            return Name(spelling: name, sounds: sounds(of: name))
        }
    }

    /// Lowercase without accents, one letter for each of c/k/q, i/y, s/z and f/ph,
    /// and no doubled letters.
    private static func sounds(of word: String) -> [UInt32] {
        var result: [UInt32] = []
        let plain = word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "ph", with: "f")
        for scalar in plain.unicodeScalars {
            let sound: Unicode.Scalar =
                switch scalar {
                case "c", "q": "k"
                case "y": "i"
                case "z": "s"
                default: scalar
                }
            if result.last != sound.value { result.append(sound.value) }
        }
        return result
    }

    /// The fewest letters to add, drop or swap to get from one to the other.
    private static func distance(_ first: [UInt32], _ second: [UInt32]) -> Int {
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
