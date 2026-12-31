import Testing

@testable import CadenceMac

struct CursorSnapshotTests {
    private let content = FocusedField.Content(length: 300, selection: 250..<250)

    @Test func keepsOnlyTheTextJustBeforeTheCursor() throws {
        let around = String(repeating: "a", count: 150) + String(repeating: "b", count: 200)
        let snapshot = try #require(
            CursorSnapshot(field: 1, content: content, around: around + "after", from: 0))
        let before = try #require(snapshot.textBefore(in: 1, content: content))
        #expect(before == String(repeating: "a", count: 100) + String(repeating: "b", count: 100))
    }

    /// Anything that moved since the key press means: change nothing.
    @Test func isForgottenWhenTheFieldOrCursorChanged() throws {
        let snapshot = try #require(
            CursorSnapshot(field: 1, content: content, around: "text", from: 246))
        #expect(snapshot.textBefore(in: 2, content: content) == nil)
        var moved = content
        moved.selection = 10..<10
        #expect(snapshot.textBefore(in: 1, content: moved) == nil)
        var edited = content
        edited.length = 301
        #expect(snapshot.textBefore(in: 1, content: edited) == nil)
    }

    @Test func needsAFieldThatSaysWhereItsCursorIs() {
        #expect(CursorSnapshot(field: 1, content: .init(), around: "text", from: 0) == nil)
    }
}
