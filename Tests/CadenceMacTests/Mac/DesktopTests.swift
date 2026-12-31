import AppKit
import CadenceCore
import Carbon.HIToolbox
import Synchronization
import Testing

@testable import CadenceMac

/// Counts what is done to it.
private final class UntouchedPasteboard: PasteboardAccess {
    let reads = Mutex(0)
    let writes = Mutex(0)
    var changeCount: Int { 0 }
    func read() -> PasteboardContents {
        reads.withLock { $0 += 1 }
        return PasteboardContents()
    }
    func write(_ contents: PasteboardContents) { writes.withLock { $0 += 1 } }
    func writePrivately(_ offer: OfferedText) { writes.withLock { $0 += 1 } }
}

/// Uses real apps, the real clipboard and the real microphone of a build server.
/// Runs only when `CADENCE_DESKTOP_TESTS` is set, because it takes over the
/// screen.
@MainActor
@Suite(
    .serialized, .timeLimit(.minutes(1)),
    .enabled(if: ProcessInfo.processInfo.environment["CADENCE_DESKTOP_TESTS"] != nil))
struct DesktopTests {
    @Test(arguments: [false, true])
    func textReachesTextEditOnce(alwaysPastes: Bool) async throws {
        let folder = try ScratchFolder()
        try folder.write("Before. ", to: "note.txt")
        let app = try open("com.apple.TextEdit", [folder.file("note.txt").path])
        defer { app.forceTerminate() }
        // Being in front does not mean the document can take text yet.
        waitFor { text(of: app) == "Before. " }
        try #require(text(of: app) == "Before. ", "TextEdit never showed the document")
        putOnClipboard("the user's own text")

        let inserter = CursorInserter(alwaysPastes: alwaysPastes)
        #expect(await insert("Héllo 👋 world.", with: inserter) == .inserted)
        pause(1.5)
        // A busy server can briefly refuse to say what the document holds.
        waitFor { text(of: app) != nil }
        // The cursor starts at the beginning of the document.
        #expect(text(of: app) == "Héllo 👋 world.Before. ")
        #expect(NSPasteboard.general.string(forType: .string) == "the user's own text")
    }

    /// Also for a Live Stream phrase, which takes its own way to the cursor.
    @Test(arguments: [false, true])
    func textCarriesOnTheSentenceBeforeTheCursor(asPhrase: Bool) async throws {
        let folder = try ScratchFolder()
        try folder.write("I think", to: "note.txt")
        let app = try open("com.apple.TextEdit", [folder.file("note.txt").path])
        defer { app.forceTerminate() }
        waitFor { text(of: app) == "I think" }
        let field = try #require(focusedElement(of: app))
        var end = CFRange(location: 7, length: 0)
        let range = try #require(AXValueCreate(.cfRange, &end))
        AXUIElementSetAttributeValue(field, "AXSelectedTextRange" as CFString, range)

        // The reader can be too slow for a TextEdit that has only just opened.
        var screen = try await screenContext()
        for _ in 1...5 where screen.cursor == nil { screen = try await screenContext() }
        let inserter = CursorInserter()
        inserter.fitNext(to: screen)
        if asPhrase {
            let result = await inserter.insertPhrase(
                "The plan works.", into: app.processIdentifier, permit: TypingPermit())
            #expect(result == .inserted)
        } else {
            #expect(await insert("The plan works.", with: inserter) == .inserted)
        }
        pause(1.5)
        waitFor { text(of: app) != nil }
        #expect(text(of: app) == "I think the plan works.")
    }

    /// Someone can switch apps while a slow clipboard is being read.
    @Test func nothingIsPastedIntoAnotherApp() async throws {
        let folder = try ScratchFolder()
        try folder.write("Before. ", to: "note.txt")
        let app = try open("com.apple.TextEdit", [folder.file("note.txt").path])
        defer { app.forceTerminate() }
        let clipboard = UntouchedPasteboard()
        let inserter = CursorInserter(
            alwaysPastes: true, pasteboard: clipboard, frontApp: { getpid() })
        #expect(await insert("private notes", with: inserter) == .notInserted(.rejectedByApp))
        #expect(clipboard.reads.withLock { $0 } == 1)
        #expect(clipboard.writes.withLock { $0 } == 0)
        pause(1)
        #expect(text(of: app) == "Before. ")
    }

    /// Chromium is the reason for checking every insertion.
    @Test func textReachesChromeOnce() async throws {
        let page = """
            <title>empty</title><textarea autofocus
            oninput="document.title = 'got:' + this.value + ':end'"></textarea>
            """
        let (app, folder) = try openInChrome(page)
        defer { withExtendedLifetime(folder) { _ = app.forceTerminate() } }
        putOnClipboard("the user's own text")

        let inserter = CursorInserter()
        for expected in ["One.", "One.One."] {
            #expect(await insert("One.", with: inserter) == .inserted)
            pause(1.5)
            #expect(windowTitle(of: app)?.contains("got:\(expected):end") == true,
                "title: \(windowTitle(of: app) ?? "none")")
        }
        #expect(NSPasteboard.general.string(forType: .string) == "the user's own text")
    }

    /// A busy page reads the clipboard late. It used to get what the user had copied
    /// before, while Cadence reported success.
    @Test(arguments: [(1.6, true), (5.0, false)])
    func aSlowPageNeverGetsTheUsersClipboard(busyFor seconds: Double, arrives: Bool) async throws {
        let page = """
            <title>empty</title><textarea autofocus
            onkeydown="if (event.metaKey) { const end = Date.now() + \(seconds * 1000); while (Date.now() < end); }"
            oninput="document.title = 'got:' + this.value + ':end'"></textarea>
            """
        let (app, folder) = try openInChrome(page)
        defer { withExtendedLifetime(folder) { _ = app.forceTerminate() } }
        putOnClipboard("the user's own text")

        let result = await insert("One.", with: CursorInserter(alwaysPastes: true))
        #expect(result == (arrives ? .inserted : .notInserted(.rejectedByApp)))
        pause(arrives ? 1.5 : 3.5)
        let title = windowTitle(of: app) ?? "none"
        #expect(title.contains("got:One.:end") == arrives, "title: \(title)")
        #expect(!title.contains("the user's own text"), "title: \(title)")
        // Given back in the end, whatever the page did.
        waitFor { NSPasteboard.general.string(forType: .string) == "the user's own text" }
        #expect(NSPasteboard.general.string(forType: .string) == "the user's own text")
    }

    @Test func passwordFieldsStayEmpty() async throws {
        let page = """
            <title>empty</title><input type=password autofocus
            oninput="document.title = 'got something'">
            """
        let (app, folder) = try openInChrome(page)
        defer { withExtendedLifetime(folder) { _ = app.forceTerminate() } }
        noteFocus()
        let screen = try await screenContext()
        let terms = screen.terms
        #expect(screen.cursor == nil)
        // The names of apps show that the reader did run.
        #expect(!terms.isEmpty)
        #expect(terms.allSatisfy { $0.source == .application })
        let result = await insert("secret", with: CursorInserter())
        pause(1)
        note("title: \(windowTitle(of: app) ?? "none")")
        #expect(result == .notInserted(.rejectedByApp))
        // Live Stream Mode may try both again, so it has to know nothing was sent.
        let inserter = CursorInserter()
        let (pid, permit) = (app.processIdentifier, TypingPermit())
        #expect(await inserter.insertPhrase("secret", into: pid, permit: permit) == .notSent(.rejectedByApp))
        #expect(await inserter.insertPhrase("secret", into: pid + 1, permit: permit)
            == .notSent(.otherAppInFront))
        pause(0.5)
        #expect(windowTitle(of: app)?.contains("got") != true)
    }

    @Test func aCorrectionInTextEditIsNoticed() async throws {
        let folder = try ScratchFolder()
        try folder.write("Siobhan knows. ", to: "Koryei.txt")
        let app = try open("com.apple.TextEdit", [folder.file("Koryei.txt").path])
        defer { app.forceTerminate() }

        // The reader gives up after a quarter of a second, and a TextEdit that has only
        // just opened can be slower than that on a busy build server. So look again.
        func namesTheDocument(_ terms: [ScreenTerm]) -> Bool {
            terms.contains { $0.spelling == "Koryei" && $0.source == .documentPath }
        }
        var found = try await screenTerms()
        for _ in 1...5 where !namesTheDocument(found) { found = try await screenTerms() }
        note("screen terms: \(found.filter { $0.source != .application }.map(\.spelling))")
        #expect(namesTheDocument(found))

        var learned: [Correction] = []
        let watcher = CorrectionWatcher { learned.append($0) }
        #expect(
            await insert("Ask Koriey now. ", with: CursorInserter(corrections: watcher))
                == .inserted)
        pause(1.5)
        let field = try #require(focusedElement(of: app))
        var word = CFRange(location: 4, length: 6)
        let range = try #require(AXValueCreate(.cfRange, &word))
        AXUIElementSetAttributeValue(field, "AXSelectedTextRange" as CFString, range)
        AXUIElementSetAttributeValue(field, "AXSelectedText" as CFString, "Koryei" as CFString)
        #expect(text(of: app) == "Ask Koryei now. Siobhan knows. ")
        for _ in 1...50 where learned.isEmpty { try await Task.sleep(for: .milliseconds(300)) }
        #expect(learned.map(\.heard) == ["Koriey"])
        #expect(learned.map(\.written) == ["Koryei"])
    }

    /// The whole way: heard wrongly, corrected in another app, right next time.
    @Test func correctingWAPToWhopFixesTheNextDictation() async throws {
        let folder = try ScratchFolder()
        try folder.write("Thanks. ", to: "note.txt")
        let app = try open("com.apple.TextEdit", [folder.file("note.txt").path])
        defer { app.forceTerminate() }
        note("WAP is \(Spelling.kind(of: "WAP")), Whop is \(Spelling.kind(of: "Whop"))")

        let matcher = try NameMatcher()
        let store = VocabularyStore(directory: folder.url, matcher: matcher)
        let watcher = CorrectionWatcher(isKnownName: matcher.knows) { try? store.learn($0) }
        let spoken = "I sell it on WAP now. "
        #expect(
            await insert(spoken, with: CursorInserter(corrections: watcher)) == .inserted)
        pause(1)
        let field = try #require(focusedElement(of: app))
        var word = CFRange(location: 13, length: 3)
        let range = try #require(AXValueCreate(.cfRange, &word))
        AXUIElementSetAttributeValue(field, "AXSelectedTextRange" as CFString, range)
        AXUIElementSetAttributeValue(field, "AXSelectedText" as CFString, "Whop" as CFString)
        #expect(text(of: app) == "I sell it on Whop now. Thanks. ")
        for _ in 1...25 where store.dictionary.entries.isEmpty {
            try await Task.sleep(for: .milliseconds(300))
        }
        let nextLaunch = VocabularyStore(directory: folder.url, matcher: matcher)
        #expect(nextLaunch.clean("Open WAP for me.") == "Open Whop for me.")
    }

    @Test func microphoneDeliversEverythingAndCanBeUsedAgain() async throws {
        guard let device = InputDevice.current else {
            note("this Mac has no microphone")
            return
        }
        note("microphone at \(device.sampleRate) Hz")
        let microphone = Microphone()
        microphone.prepare()
        for _ in 1...2 {
            let audio = try microphone.start()
            try await Task.sleep(for: .seconds(1))
            microphone.stop()
            var count = 0
            for try await samples in audio { count += samples.count }
            note("\(count) samples in about a second")
            #expect((8_000...24_000).contains(count))
        }
    }

    /// Ordinary keys must stay unwatched while Cadence is idle.
    @Test func theDictationKeyIsNoticedInOtherApps() throws {
        _ = NSApplication.shared
        var events: [HotkeyGesture.Event] = []
        let monitor = HotkeyMonitor(choice: .rightOption)
        monitor.onEvent = { event, _ in events.append(event) }
        monitor.start()
        defer { monitor.stop() }

        func press(_ key: CGKeyCode, isDown: Bool, flags: UInt64?) throws {
            let event = try #require(
                CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: isDown))
            if let flags {
                event.type = .flagsChanged
                event.flags = CGEventFlags(rawValue: flags)
            }
            event.post(tap: .cghidEventTap)
            handleEvents(for: 0.3)
        }
        noteFocus()
        let escape: CGKeyCode = 53
        try press(escape, isDown: true, flags: nil)
        try press(escape, isDown: false, flags: nil)
        try press(61, isDown: true, flags: 0x8_0040)
        monitor.watchesTyping = true
        handleEvents(for: 0.3)
        let letter: CGKeyCode = 0
        try press(letter, isDown: true, flags: nil)
        try press(letter, isDown: false, flags: nil)
        // macOS keeps Option-Esc to itself, so this is not among the events.
        #expect(!monitor.isEscapeDown)
        try press(escape, isDown: true, flags: nil)
        #expect(monitor.isEscapeDown)
        try press(escape, isDown: false, flags: nil)
        try press(61, isDown: false, flags: 0)
        // Our own Command-V is not typing: it would undo the tap that ends a session.
        #expect(PasteShortcut.press(key: PasteShortcut.currentKey()))
        handleEvents(for: 0.3)
        // If Command seemed to be down still, the next Esc would be a shortcut of macOS.
        let flags = CGEventSource.flagsState(.combinedSessionState)
        note("modifiers after pasting: \(flags.rawValue)")
        #expect(!flags.contains(.maskCommand))
        try press(escape, isDown: true, flags: nil)
        try press(escape, isDown: false, flags: nil)
        // Leaves out Option-Esc, so that a macOS that reports it passes as well.
        #expect(events.filter { $0 != .escape } == [.down, .otherKey, .up])
        #expect(events.last == .escape)
    }

    // MARK: - Helpers

    /// Key monitors only work while the app handles its events.
    private func handleEvents(for seconds: Double) {
        let end = Date() + seconds
        while Date() < end {
            if let event = NSApp.nextEvent(
                matching: .any, until: Date() + 0.05, inMode: .default, dequeue: true)
            {
                NSApp.sendEvent(event)
            }
        }
    }

    /// Written at once, unlike `print`, so that it survives a stuck test.
    private func note(_ text: String) {
        FileHandle.standardError.write(Data("Desktop test: \(text)\n".utf8))
    }

    private func insert(_ text: String, with inserter: CursorInserter) async -> InsertionResult {
        let started = ContinuousClock.now
        let result = await inserter.insert(text)
        note("insert took \(ContinuousClock.now - started): \(result)")
        return result
    }

    /// Waits without blocking the main thread, which the reader needs at first.
    private func screenTerms() async throws -> [ScreenTerm] {
        try await screenContext().terms
    }

    private func screenContext() async throws -> ScreenContext {
        let seen = ScreenReader().begin()
        try await Task.sleep(for: .seconds(1))
        return seen.finish()
    }

    /// The folder holds the page and has to outlive the app.
    private func openInChrome(_ page: String) throws -> (NSRunningApplication, ScratchFolder) {
        let folder = try ScratchFolder()
        try folder.write(page, to: "page.html")
        let app = try open(
            "com.google.Chrome", [folder.file("page.html").path],
            options: [
                "--no-first-run", "--no-default-browser-check", "--use-mock-keychain",
                "--user-data-dir=\(folder.file("profile").path)",
            ])
        pause(3)
        return (app, folder)
    }

    private func open(
        _ bundle: String, _ files: [String], options: [String] = []
    ) throws -> NSRunningApplication {
        try #require(AXIsProcessTrusted(), "These tests need Accessibility access")
        note("opening \(bundle)")
        try launch(bundle, files, options)
        for attempt in 1...80 {
            pause(0.25)
            if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundle {
                pause(1.5)
                note("\(bundle) is in front")
                return front
            }
            // On a fresh Mac, an app's slow first start can end behind another app.
            if attempt % 24 == 0, options.isEmpty { try launch(bundle, files, options) }
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nothing"
        throw Unavailable(reason: "\(bundle) did not come to the front; \(front) is there")
    }

    /// Does not wait: if macOS asks a question, nobody would answer it.
    private func launch(_ bundle: String, _ files: [String], _ options: [String]) throws {
        let process = Process()
        if options.isEmpty {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-F", "-b", bundle] + files
        } else {
            // Started directly, as browser test tools do, so that macOS does not
            // first ask whether to open a downloaded app.
            let app = try #require(
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle))
            process.executableURL = Bundle(url: app)?.executableURL
            process.arguments = options + files
            process.standardError = FileHandle.nullDevice
        }
        try process.run()
    }

    private struct Unavailable: Error { let reason: String }

    /// Waits for a slow build server, and gives up after ten seconds.
    private func waitFor(_ isReady: () -> Bool) {
        let end = Date() + 10
        while !isReady(), Date() < end { pause(0.25) }
    }

    /// Lets macOS deliver news such as which app is in front.
    private func pause(_ seconds: Double) {
        let end = Date() + seconds
        // Returns early when there is nothing to wait for, so ask repeatedly.
        while Date() < end {
            RunLoop.main.run(until: min(end, Date() + 0.05))
            usleep(5_000)
        }
    }

    /// What Cadence can see of the place that has the keyboard.
    private func noteFocus() {
        let front = NSWorkspace.shared.frontmostApplication
        note("""
            in front: \(front?.bundleIdentifier ?? "nothing"), \
            secure input: \(IsSecureEventInputEnabled()), \
            may listen to keys: \(CGPreflightListenEventAccess())
            """)
        if let front, case .found(let element) = FocusedElement.find(in: front.processIdentifier) {
            note("focus: \(element.describe())")
        }
    }

    private func putOnClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func text(of app: NSRunningApplication) -> String? {
        focusedElement(of: app).flatMap { attribute("AXValue", of: $0) as? String }
    }

    private func focusedElement(of app: NSRunningApplication) -> AXUIElement? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        return attribute("AXFocusedUIElement", of: element).map { $0 as! AXUIElement }
    }

    private func windowTitle(of app: NSRunningApplication) -> String? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        return attribute("AXFocusedWindow", of: element).flatMap {
            attribute("AXTitle", of: $0 as! AXUIElement) as? String
        }
    }

    private func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }
}
