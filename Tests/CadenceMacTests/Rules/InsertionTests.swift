import CadenceCore
import Foundation
import Synchronization
import Testing

@testable import CadenceMac

struct InsertionRulesTests {
    private let textArea = FocusedField(
        role: "AXTextArea", canSetSelectedText: true,
        content: .init(length: 10, selection: 10..<10))

    private func firstStep(
        _ field: FocusedField?, secure: Bool = false, ignores: Bool = false
    ) -> InsertionRules.Step {
        InsertionRules.firstStep(
            for: field, isSecureInputOn: secure, appIgnoresAccessibility: ignores)
    }

    @Test func passwordsAreNeverTouched() {
        var password = textArea
        password.subrole = "AXSecureTextField"
        #expect(firstStep(password) == .stop(.rejectedByApp))
        #expect(firstStep(textArea, secure: true) == .stop(.rejectedByApp))
        #expect(firstStep(nil, secure: true) == .stop(.rejectedByApp))
    }

    @Test func onlyVerifiableFieldsAreSetDirectly() {
        #expect(firstStep(textArea) == .setSelectedText)
        #expect(firstStep(textArea, ignores: true) == .paste)
        var unreadable = textArea
        unreadable.content = .init()
        #expect(firstStep(unreadable) == .paste)
    }

    /// Terminals, spreadsheets and Chromium apps describe themselves poorly.
    @Test func onlyClearlyWrongPlacesAreRefused() {
        #expect(firstStep(FocusedField(role: "AXButton")) == .stop(.noTextField))
        #expect(firstStep(FocusedField(role: "AXOutline")) == .stop(.noTextField))
        #expect(firstStep(FocusedField(role: "AXTextArea")) == .paste)
        #expect(firstStep(FocusedField(role: "AXCell")) == .paste)
        #expect(firstStep(FocusedField(role: "AXWebArea")) == .paste)
        #expect(firstStep(nil) == .paste)
    }

    @Test func textIsNeverSentTwice() {
        // Chromium: "done", but nothing happened.
        #expect(InsertionRules.afterSetting(.accepted, contentChanged: false) == .paste)
        #expect(InsertionRules.afterSetting(.accepted, contentChanged: true) == .inserted)
        // An error message does not prove that nothing happened.
        #expect(InsertionRules.afterSetting(.refused, contentChanged: true) == .inserted)
        // A busy app may still act later.
        #expect(
            InsertionRules.afterSetting(.none, contentChanged: false) == .stop(.rejectedByApp))
    }

    @Test func overdueTextNeverArrivesLater() {
        let slow = InsertionAttempt()
        #expect(slow.giveUp())
        #expect(!slow.commit())

        let sent = InsertionAttempt()
        #expect(sent.commit())
        #expect(!sent.giveUp())
        // The app ignored it, but it is now too late to try pasting.
        #expect(!sent.withdraw())
        #expect(!sent.commit())
    }
}

struct OfferedTextTests {
    /// Trying again would otherwise insert the text twice.
    @Test func aPasteReportedAsFailedNeverArrives() {
        let offer = OfferedText("Hello")
        #expect(offer.withdraw())
        #expect(offer.take() == "")
        #expect(offer.takenAt == nil)
    }

    @Test func aPasteThatArrivedIsNeverReportedAsFailed() {
        let offer = OfferedText("Hello")
        #expect(offer.take() == "Hello")
        #expect(!offer.withdraw())
        #expect(offer.take() == "Hello")
    }

    /// The app would paste what the user had copied before.
    @Test func theClipboardIsNotReturnedBeforeTheAppHasReadIt() {
        #expect(!ClipboardLoan.isOver(age: .seconds(1), sinceTaken: nil))
        #expect(!ClipboardLoan.isOver(age: .seconds(5), sinceTaken: .milliseconds(10)))
        #expect(ClipboardLoan.isOver(age: .seconds(5), sinceTaken: .seconds(1)))
    }

    @Test func aClipboardManagerDoesNotEndTheLoanEarly() {
        #expect(!ClipboardLoan.isOver(age: .milliseconds(500), sinceTaken: .milliseconds(490)))
    }

    @Test func anAppThatHangsDoesNotKeepTheClipboard() {
        #expect(ClipboardLoan.isOver(age: .seconds(10), sinceTaken: nil))
    }
}

struct PasteboardSwapTests {
    private let picture = PasteboardContents(items: [
        [.init(type: "public.png", data: Data([1, 2])), .init(type: "public.tiff", data: Data([3]))],
        [.init(type: "public.utf8-plain-text", data: Data("second item".utf8))],
    ])

    private func paste(
        _ text: String, with swap: inout PasteboardSwap, on pasteboard: FakePasteboard
    ) -> Int {
        let original = swap.original(on: pasteboard)
        return swap.place(OfferedText(text), keeping: original, on: pasteboard)
    }

    @Test func everythingComesBack() {
        let pasteboard = FakePasteboard(picture)
        var swap = PasteboardSwap()
        let id = paste("Hello", with: &swap, on: pasteboard)
        #expect(pasteboard.read() == .text("Hello"))
        swap.giveBack(id, on: pasteboard)
        #expect(pasteboard.read() == picture)
        #expect(!swap.isActive)
    }

    @Test func quittingReturnsTheUsersContents() {
        let pasteboard = FakePasteboard(picture)
        var swap = PasteboardSwap()
        _ = paste("Hello", with: &swap, on: pasteboard)
        swap.giveBackNow(on: pasteboard)
        #expect(pasteboard.read() == picture)
        swap.giveBackNow(on: pasteboard)
        #expect(pasteboard.read() == picture)
    }

    @Test func somethingCopiedInTheMeantimeStays() {
        let pasteboard = FakePasteboard(picture)
        var swap = PasteboardSwap()
        let id = paste("Hello", with: &swap, on: pasteboard)
        pasteboard.write(.text("copied by the user"))
        swap.giveBack(id, on: pasteboard)
        #expect(pasteboard.read() == .text("copied by the user"))
    }

    @Test func twoQuickDictationsKeepTheUsersContents() {
        let pasteboard = FakePasteboard(picture)
        var swap = PasteboardSwap()
        let first = paste("One", with: &swap, on: pasteboard)
        let second = paste("Two", with: &swap, on: pasteboard)
        // The first restore is due while the second paste is still under way.
        swap.giveBack(first, on: pasteboard)
        #expect(pasteboard.read() == .text("Two"))
        #expect(!swap.isCurrent(first) && swap.isCurrent(second))
        swap.giveBack(second, on: pasteboard)
        #expect(pasteboard.read() == picture)
    }
}

extension PasteboardContents {
    fileprivate static func text(_ text: String) -> Self {
        .init(items: [[.init(type: "public.utf8-plain-text", data: Data(text.utf8))]])
    }
}

private final class FakePasteboard: PasteboardAccess {
    private let state: Mutex<(contents: PasteboardContents, count: Int)>
    init(_ contents: PasteboardContents) { state = Mutex((contents, 7)) }

    var changeCount: Int { state.withLock { $0.count } }
    func read() -> PasteboardContents { state.withLock { $0.contents } }
    func write(_ contents: PasteboardContents) {
        state.withLock { $0 = (contents, $0.count + 1) }
    }
    func writePrivately(_ offer: OfferedText) { write(.text(offer.text)) }
}
