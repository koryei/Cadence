/// What stood before the cursor when the dictation key was pressed.
///
/// It is only held in memory, until the text of that dictation is inserted.
struct CursorSnapshot: Sendable, Equatable {
    /// In UTF-16 units, as Accessibility counts.
    static let reach = 200

    private let field: UInt
    private let content: FocusedField.Content
    private let before: String

    /// - Parameters:
    ///   - field: tells one text field from another.
    ///   - around: text of the field that starts at `start` and reaches the cursor.
    /// - Returns: nil if the field does not say where its cursor is.
    init?(field: UInt, content: FocusedField.Content, around: String, from start: Int) {
        guard content.length != nil, let cursor = content.selection?.lowerBound, cursor >= start
        else { return nil }
        self.field = field
        self.content = content
        before = String(
            decoding: Array(around.utf16.prefix(cursor - start).suffix(Self.reach)),
            as: UTF16.self)
    }

    /// Nil if the field, the cursor or the amount of text has changed since, because
    /// what was read may then no longer be what stands before the cursor.
    func textBefore(in field: UInt, content: FocusedField.Content) -> String? {
        field == self.field && content == self.content ? before : nil
    }
}
