import Foundation

/// What appeared in a text field between two readings of it.
///
/// The field usually keeps everything that was dictated before, so the new text
/// is the part that was not there. An app may also write at the cursor rather
/// than at the end, so the part is found by trying every place the old text
/// could have been split in two, and taking the first split that is at a word
/// boundary. Since the scoring rule ignores whitespace around the whole text,
/// a space that belongs to either side of the split makes no difference.
public enum InsertedText {
    public static func between(before: String, after: String) -> String {
        guard before != after else { return "" }
        let old = Array(before)
        let new = Array(after)
        let splits = (0...old.count).filter { split in
            new.starts(with: old[0..<split]) && new.suffix(old.count - split).elementsEqual(old[split...])
        }
        // No split puts the old text back together, so the field was rewritten
        // rather than added to, and what is there now is what the app produced.
        guard let split = splits.first(where: { isWordBoundary($0, in: old) }) ?? splits.first else {
            return after
        }
        return String(new[split..<(new.count - (old.count - split))])
    }

    private static func isWordBoundary(_ split: Int, in text: [Character]) -> Bool {
        split == 0 || split == text.count || text[split - 1].isWhitespace || text[split].isWhitespace
    }
}
