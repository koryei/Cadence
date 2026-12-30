import Foundation

/// Everything on a clipboard: several items, each in several formats. The order
/// of formats matters, because apps take the first one they understand.
struct PasteboardContents: Sendable, Equatable {
    struct Format: Sendable, Equatable {
        var type: String
        var data: Data
    }
    var items: [[Format]] = []
}

/// The system clipboard, or a stand-in for tests.
protocol PasteboardAccess: Sendable {
    /// Goes up whenever any app changes the clipboard.
    var changeCount: Int { get }
    func read() -> PasteboardContents
    func write(_ contents: PasteboardContents)
    /// Marks the text so that clipboard managers do not record it and other
    /// devices do not receive it.
    func writePrivately(_ text: String)
}

/// Borrows the clipboard for a paste and gives the old contents back.
struct PasteboardSwap {
    private struct Loan {
        let id: Int
        let original: PasteboardContents
        let changeCount: Int
    }
    private var loan: Loan?
    private var lastID = 0

    var isActive: Bool { loan != nil }

    /// What to give back later. Reading can be slow, because the app that copied
    /// something may only now have to produce it.
    func original(on pasteboard: some PasteboardAccess) -> PasteboardContents {
        // Two dictations in quick succession: the clipboard still holds our own
        // text, and the user's contents are the ones we already have.
        if let loan, loan.changeCount == pasteboard.changeCount { return loan.original }
        return pasteboard.read()
    }

    /// Puts the text on the clipboard. Returns a number for `giveBack`.
    mutating func place(
        _ text: String, keeping original: PasteboardContents, on pasteboard: some PasteboardAccess
    ) -> Int {
        pasteboard.writePrivately(text)
        lastID += 1
        loan = Loan(id: lastID, original: original, changeCount: pasteboard.changeCount)
        return lastID
    }

    /// Restores the old contents, unless something newer is on the clipboard. A
    /// number from an earlier paste does nothing, because the current paste has
    /// not been read by the other app yet.
    mutating func giveBack(_ id: Int, on pasteboard: some PasteboardAccess) {
        guard let loan, loan.id == id else { return }
        self.loan = nil
        guard pasteboard.changeCount == loan.changeCount else { return }
        pasteboard.write(loan.original)
    }
}
