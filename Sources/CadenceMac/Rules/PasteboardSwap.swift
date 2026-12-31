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
    /// devices do not receive it. It is handed over when an app asks for it.
    func writePrivately(_ offer: OfferedText)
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
    func original(on pasteboard: any PasteboardAccess) -> PasteboardContents {
        // Two dictations in quick succession: the clipboard still holds our own
        // text, and the user's contents are the ones we already have.
        if let loan, loan.changeCount == pasteboard.changeCount { return loan.original }
        return pasteboard.read()
    }

    /// Puts the text on the clipboard. Returns a number for `giveBack`.
    mutating func place(
        _ offer: OfferedText, keeping original: PasteboardContents,
        on pasteboard: any PasteboardAccess
    ) -> Int {
        pasteboard.writePrivately(offer)
        lastID += 1
        loan = Loan(id: lastID, original: original, changeCount: pasteboard.changeCount)
        return lastID
    }

    /// Whether this paste still has the clipboard.
    func isCurrent(_ id: Int) -> Bool { loan?.id == id }

    /// Restores the old contents at once, whichever paste has the clipboard.
    mutating func giveBackNow(on pasteboard: any PasteboardAccess) {
        if let loan { giveBack(loan.id, on: pasteboard) }
    }

    /// Restores the old contents, unless something newer is on the clipboard. A
    /// number from an earlier paste does nothing, because the current paste has
    /// not been read by the other app yet.
    mutating func giveBack(_ id: Int, on pasteboard: any PasteboardAccess) {
        guard let loan, loan.id == id else { return }
        self.loan = nil
        guard pasteboard.changeCount == loan.changeCount else { return }
        pasteboard.write(loan.original)
    }
}
