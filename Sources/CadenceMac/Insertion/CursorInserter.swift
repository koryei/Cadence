import AppKit
import CadenceCore
import Carbon.HIToolbox
import Synchronization

/// Puts text at the cursor of whichever app is in front.
///
/// `InsertionRules` decides what to do; this carries it out. Work happens on one
/// queue, because messages to other apps wait for their answers.
///
/// `@unchecked Sendable`: `swap` and `deafApps` are used only on `queue`.
public final class CursorInserter: TextInserter, @unchecked Sendable {
    /// After this long the text stays in history, whatever the other app does.
    private static let timeLimit = 2.0
    /// An app that needs this long just to describe its text field would also be
    /// late to paste, when the clipboard already holds something else again.
    private static let longestDescription = Duration.seconds(1)
    /// Apps read the clipboard some time after Command-V. One that takes longer gets
    /// nothing any more, and the text stays in history.
    private static let longestWait = Duration.seconds(3)
    /// From reading the clipboard until the text shows up in the field.
    private static let longestPaste = Duration.milliseconds(900)

    private let queue = DispatchQueue(label: "Cadence insertion", qos: .userInteractive)
    private let pasteboard: any PasteboardAccess
    private let frontApp: @Sendable () -> pid_t?
    private var swap = PasteboardSwap()
    /// Apps that claimed to insert text but did not, so that only the first
    /// dictation into them pays for finding out.
    private var deafApps: Set<pid_t> = []

    private let alwaysPastes: Bool
    private let corrections: CorrectionWatcher?

    /// - Parameter corrections: told about inserted text, to learn from edits.
    public convenience init(corrections: CorrectionWatcher? = nil) {
        self.init(alwaysPastes: false, corrections: corrections)
    }

    /// Tests use this to check pasting in an app that would not need it, and to
    /// stand in for the clipboard and the app in front.
    init(
        alwaysPastes: Bool, corrections: CorrectionWatcher? = nil,
        pasteboard: any PasteboardAccess = SystemPasteboard(),
        frontApp: @escaping @Sendable () -> pid_t? = {
            NSWorkspace.shared.frontmostApplication?.processIdentifier
        }
    ) {
        self.alwaysPastes = alwaysPastes
        self.pasteboard = pasteboard
        self.frontApp = frontApp
        self.corrections = corrections
    }

    public func insert(_ text: String) async -> InsertionResult {
        switch await Target.find(for: text) {
        case .ownWindow(let result): return result
        case .none: return .notInserted(.noTextField)
        case .app(let app, let pasteKey):
            guard AXIsProcessTrusted() else { return .notInserted(.permissionMissing) }
            return await insert(text, into: app, pasteKey: pasteKey)
        }
    }

    /// Call before quitting, so that the user gets their clipboard back.
    public func returnClipboard() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async { [self] in
                let wait = swap.isActive ? 1.0 : 0
                queue.asyncAfter(deadline: .now() + wait) { [self] in
                    // Promised text would be gone with Cadence, and the user's own too.
                    swap.giveBackNow(on: pasteboard)
                    done.resume()
                }
            }
        }
    }

    // MARK: - Steps

    private func insert(
        _ text: String, into app: pid_t, pasteKey: CGKeyCode
    ) async -> InsertionResult {
        let attempt = InsertionAttempt()
        return await withCheckedContinuation { continuation in
            let answer = SingleAnswer(continuation)
            queue.async { [self] in
                answer.give(perform(text, app: app, pasteKey: pasteKey, attempt: attempt))
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.timeLimit) {
                if attempt.giveUp() { answer.give(.notInserted(.rejectedByApp)) }
            }
        }
    }

    private func perform(
        _ text: String, app: pid_t, pasteKey: CGKeyCode, attempt: InsertionAttempt
    ) -> InsertionResult {
        let started = ContinuousClock.now
        var element: FocusedElement?
        switch FocusedElement.find(in: app) {
        case .found(let found): element = found
        case .unknown: break
        case .notResponding: return .notInserted(.rejectedByApp)
        }
        let field = element?.describe()
        guard ContinuousClock.now - started < Self.longestDescription else {
            return .notInserted(.rejectedByApp)
        }

        switch InsertionRules.firstStep(
            for: field, isSecureInputOn: IsSecureEventInputEnabled(),
            appIgnoresAccessibility: alwaysPastes || deafApps.contains(app))
        {
        case .stop(let reason):
            return .notInserted(reason)
        case .setSelectedText:
            guard let element, let field, attempt.commit() else {
                return .notInserted(.rejectedByApp)
            }
            let reply = element.setSelectedText(text)
            // Usually visible at once. A busy app gets more time.
            let changed = waitForChange(
                in: element, from: field.content, upTo: .milliseconds(reply == .none ? 500 : 120))
            switch InsertionRules.afterSetting(reply, contentChanged: changed) {
            case .inserted:
                watch(text, in: element, at: field)
                return .inserted
            case .stop(let reason): return .notInserted(reason)
            case .paste:
                deafApps.insert(app)
                guard attempt.withdraw() else { return .notInserted(.rejectedByApp) }
            }
        case .paste:
            break
        }
        return paste(text, into: app, key: pasteKey, element: element, field: field, attempt: attempt)
    }

    private func paste(
        _ text: String, into app: pid_t, key: CGKeyCode, element: FocusedElement?, field: FocusedField?,
        attempt: InsertionAttempt
    ) -> InsertionResult {
        let original = swap.original(on: pasteboard)
        // Reading the clipboard can take a while, so look again. Command-V goes to
        // whichever app is in front by now, and that may be another one.
        guard frontApp() == app, !IsSecureEventInputEnabled(), attempt.commit() else {
            return .notInserted(.rejectedByApp)
        }
        let offer = OfferedText(text)
        let loan = swap.place(offer, keeping: original, on: pasteboard)
        guard PasteShortcut.press(key: key) else {
            swap.giveBack(loan, on: pasteboard)
            return .notInserted(.rejectedByApp)
        }
        giveBack(loan, after: offer, since: .now)
        guard waitUntilTaken(offer) else { return .notInserted(.rejectedByApp) }

        if let element, let field, InsertionRules.shouldCheckPaste(into: field),
            !waitForChange(in: element, from: field.content, upTo: Self.longestPaste)
        {
            return .notInserted(.rejectedByApp)
        }
        watch(text, in: element, at: field)
        return .inserted
    }

    /// Returns the clipboard once the other app has had its chance to read the text.
    private func giveBack(_ loan: Int, after offer: OfferedText, since placed: ContinuousClock.Instant) {
        queue.asyncAfter(deadline: .now() + 0.1) { [self] in
            guard swap.isCurrent(loan) else { return }
            let now = ContinuousClock.now
            if ClipboardLoan.isOver(age: now - placed, sinceTaken: offer.takenAt.map { now - $0 }) {
                swap.giveBack(loan, on: pasteboard)
            } else {
                giveBack(loan, after: offer, since: placed)
            }
        }
    }

    /// Returns false if the app did not read the text in time. It never will then.
    private func waitUntilTaken(_ offer: OfferedText) -> Bool {
        let deadline = ContinuousClock.now + Self.longestWait
        while offer.takenAt == nil {
            guard ContinuousClock.now < deadline else { return !offer.withdraw() }
            usleep(2_000)
        }
        return true
    }

    /// Only where the app says where the cursor was, so that nothing but the
    /// inserted text and its immediate surroundings is ever read again.
    private func watch(_ text: String, in element: FocusedElement?, at field: FocusedField?) {
        guard let element, let start = field?.content.selection?.lowerBound else { return }
        corrections?.watch(InsertedText(text: text, element: element, start: start))
    }

    private func waitForChange(
        in element: FocusedElement, from before: FocusedField.Content, upTo limit: Duration
    ) -> Bool {
        let deadline = ContinuousClock.now + limit
        while true {
            let now = element.content()
            // An unreadable answer proves nothing, so keep looking.
            if now.isReadable, now != before { return true }
            guard ContinuousClock.now < deadline else { return false }
            usleep(8_000)
        }
    }
}

/// Where the text should go.
private enum Target: Sendable {
    case ownWindow(InsertionResult)
    case app(pid_t, pasteKey: CGKeyCode)
    case none

    /// Text for one of Cadence's own windows, such as the practice field in
    /// setup, is inserted right here. An app cannot safely send Accessibility
    /// messages to itself from a background queue.
    @MainActor
    static func find(for text: String) -> Target {
        guard let app = NSWorkspace.shared.frontmostApplication else { return .none }
        guard app.processIdentifier == getpid() else {
            return .app(app.processIdentifier, pasteKey: PasteShortcut.currentKey())
        }
        guard let field = NSApp.keyWindow?.firstResponder as? NSTextView, field.isEditable else {
            return .none
        }
        field.insertText(text, replacementRange: field.selectedRange())
        return .ownWindow(.inserted)
    }
}

/// Lets two possible answers race; only the first one counts.
private final class SingleAnswer: Sendable {
    private let waiting: Mutex<CheckedContinuation<InsertionResult, Never>?>
    init(_ continuation: CheckedContinuation<InsertionResult, Never>) {
        waiting = Mutex(continuation)
    }
    func give(_ result: InsertionResult) {
        waiting.withLock { continuation in
            defer { continuation = nil }
            return continuation
        }?.resume(returning: result)
    }
}
