/// Finds the text we inserted again while the field around it may change.
///
/// The length of the field alone does not tell where our text ends: someone may
/// delete a letter much further on. So a few letters on both sides are remembered,
/// in memory only, and our text is what stands between them.
struct InsertedSpan {
    /// Room for a longer spelling, not for whatever is written afterwards.
    private static let mostExtra = 60
    private static let surroundings = 8

    let text: String
    let start: Int
    private let arrivedLength: Int
    private let before: String
    private let after: String

    private var end: Int { start + text.utf16.count }
    private var headStart: Int { max(0, start - Self.surroundings) }

    /// Nil if the text is not where it should be.
    ///
    /// - Parameter read: gives a part of the field, counted in UTF-16 units.
    init?(_ text: String, at start: Int, fieldLength: Int, read: (Range<Int>) -> String?) {
        let end = start + text.utf16.count
        let headStart = max(0, start - Self.surroundings)
        let tailEnd = min(fieldLength, end + Self.surroundings)
        guard end <= fieldLength, read(start..<end) == text,
            let before = headStart < start ? read(headStart..<start) : "",
            let after = end < tailEnd ? read(end..<tailEnd) : ""
        else { return nil }
        self.text = text
        self.start = start
        self.before = before
        self.after = after
        arrivedLength = fieldLength
    }

    /// Our text as it is now, or nil if it is not clear where it begins or ends.
    func current(fieldLength: Int, read: (Range<Int>) -> String?) -> String? {
        guard before.isEmpty || read(headStart..<start) == before else { return nil }
        let extra = fieldLength - arrivedLength
        let newEnd = end + extra
        if newEnd >= start,
            after.isEmpty || read(newEnd..<(newEnd + after.utf16.count)) == after
        {
            return read(start..<(end + min(extra, Self.mostExtra)))
        }
        // Something further on changed. Ours may still be as it was.
        return read(start..<end) == text ? text : nil
    }
}
