/// Tidies punctuation that arrived as a word of its own, or that a rule left
/// behind with nothing to attach to.
///
/// Speech reaches us word by word, so "hello , there" is possible. A command
/// that is taken away can also leave a comma standing alone. A writer would
/// never leave a space before a comma, nor start a page with one.
///
/// Only pause marks are joined. A dash on its own is a pause of its own, and an
/// opening quote belongs to the word after it.
enum Marks {
    static func repair(_ fragments: inout [Fragment]) {
        var result: [Fragment] = []
        for fragment in fragments {
            guard !fragment.text.isEmpty else { continue }
            guard isPauseMark(fragment) else {
                result.append(fragment)
                continue
            }
            if let last = result.last, last.hasLetterOrNumber, fragment.spacing == .space {
                result[result.count - 1].text += fragment.text
                continue
            }
            // A mark with nothing in front of it has nothing to punctuate.
            if result.isEmpty { continue }
            result.append(fragment)
        }
        fragments = result
    }

    private static func isPauseMark(_ fragment: Fragment) -> Bool {
        !fragment.text.isEmpty
            && fragment.text.utf8.allSatisfy {
                $0 == 44 || $0 == 59 || $0 == 58 || $0 == 46 || $0 == 63 || $0 == 33
            }
    }
}
