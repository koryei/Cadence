/// Writes decimals and version numbers: "two point five percent" becomes
/// "2.5%" and "version two point one" becomes "version 2.1".
///
/// "point" is also an ordinary word, so the figures after it have to be said one
/// digit at a time, with no pause mark anywhere inside. "At one point two people
/// left" is why a bare "one point" stays in words unless something else, such as
/// "percent" or "version", shows that a figure is meant.
enum SpokenDecimals {
    /// Words after which a number names a release, so it may have several points.
    private static let versionNames: Set<String> = ["version", "ios", "macos", "python", "swift"]

    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            if let decimal = read(at: index, in: fragments) {
                SpokenNumbers.replace(
                    index..<(index + decimal.length), with: decimal.pieces, in: &fragments)
            }
            index += 1
        }
    }

    private static func read(
        at start: Int, in fragments: [Fragment]
    ) -> (pieces: [String], length: Int)? {
        // Nearly every word fails here, before anything is read.
        guard start + 2 < fragments.count, fragments[start].isNumberWord,
            start == 0 || !isPartOfANumber(fragments[start - 1]),
            let whole = SpokenNumbers.read(from: start, in: fragments)
        else { return nil }

        let isVersion = start > 0 && fragments[start - 1].mark.isEmpty
            && versionNames.contains(fragments[start - 1].key)
        var end = start + whole.length
        var groups = [String(whole.value)]
        while end + 1 < fragments.count, fragments[end].key == "point",
            fragments[end - 1].mark.isEmpty, fragments[end].mark.isEmpty,
            let part = isVersion
                ? versionPart(at: end + 1, in: fragments) : digits(at: end + 1, in: fragments)
        {
            groups.append(part.text)
            end += 1 + part.length
        }
        // "two point five point" and "point twenty five" are not read in part.
        guard groups.count == 2 || (isVersion && groups.count > 2),
            end == fragments.count || !fragments[end - 1].mark.isEmpty
                || ["million", "billion"].contains(fragments[end].key)
                || !(isPartOfANumber(fragments[end]) || fragments[end].key == "point")
        else { return nil }

        var pieces = [groups.joined(separator: ".")]
        if !isVersion {
            guard let amount = withUnit(pieces[0], after: end, in: fragments) else {
                guard isPlainDecimal(whole.value, from: start, to: end, in: fragments) else {
                    return nil
                }
                return (pieces, end - start)
            }
            pieces = amount.pieces
            end = amount.end
        }
        return (pieces, end - start)
    }

    /// "2.5%", "2.5 million" and "$2.5 million".
    private static func withUnit(
        _ figure: String, after end: Int, in fragments: [Fragment]
    ) -> (pieces: [String], end: Int)? {
        guard end < fragments.count, fragments[end - 1].mark.isEmpty else { return nil }
        let unit = fragments[end].key
        if unit == "percent" { return ([figure + "%"], end + 1) }
        if unit == "per", end + 1 < fragments.count, fragments[end + 1].key == "cent" {
            return ([figure + "%"], end + 2)
        }
        guard ["million", "billion", "trillion"].contains(unit) else { return nil }
        if fragments[end].mark.isEmpty, end + 1 < fragments.count,
            let symbol = SpokenNumbers.currencySymbols[fragments[end + 1].key]
        {
            return ([symbol + figure, unit], end + 2)
        }
        return ([figure, fragments[end].stem.description], end + 1)
    }

    /// A decimal with nothing after it to confirm it.
    private static func isPlainDecimal(
        _ whole: Int, from start: Int, to end: Int, in fragments: [Fragment]
    ) -> Bool {
        // A sentence does not begin with a figure, and "one point" is a phrase.
        guard whole != 1, start > 0, !fragments[start - 1].endsSentence,
            fragments[start - 1].key != "point"
        else { return false }
        // "we have two point one is cost" lists points.
        return !(fragments[end - 1].key == "one" && fragments[end - 1].mark.isEmpty
            && end < fragments.count && ["is", "of"].contains(fragments[end].key))
    }

    /// The digits after the point, said one at a time: "one four" is "14".
    private static func digits(
        at start: Int, in fragments: [Fragment]
    ) -> (text: String, length: Int)? {
        var text = ""
        var end = start
        while end < fragments.count, let digit = SpokenDigits.value(of: fragments[end].key) {
            text.append(digit)
            end += 1
            if !fragments[end - 1].mark.isEmpty { break }
        }
        return text.isEmpty ? nil : (text, end - start)
    }

    /// One part of a version, which may be a whole number: "point fifteen".
    private static func versionPart(
        at start: Int, in fragments: [Fragment]
    ) -> (text: String, length: Int)? {
        guard fragments[start].isNumberWord,
            let number = SpokenNumbers.read(from: start, in: fragments)
        else { return nil }
        return (String(number.value), number.length)
    }

    private static func isPartOfANumber(_ fragment: Fragment) -> Bool {
        fragment.isNumberWord || fragment.key == "oh"
    }
}
