import AppKit
import CadenceCore
import Carbon.HIToolbox
import Testing

@testable import CadenceMac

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
        putOnClipboard("the user's own text")

        let inserter = CursorInserter(alwaysPastes: alwaysPastes)
        #expect(await insert("Héllo 👋 world.", with: inserter) == .inserted)
        pause(1.5)
        // The cursor starts at the beginning of the document.
        #expect(text(of: app) == "Héllo 👋 world.Before. ")
        #expect(NSPasteboard.general.string(forType: .string) == "the user's own text")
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

    @Test func passwordFieldsStayEmpty() async throws {
        let page = """
            <title>empty</title><input type=password autofocus
            oninput="document.title = 'got something'">
            """
        let (app, folder) = try openInChrome(page)
        defer { withExtendedLifetime(folder) { _ = app.forceTerminate() } }
        noteFocus()
        let result = await insert("secret", with: CursorInserter())
        pause(1)
        note("title: \(windowTitle(of: app) ?? "none")")
        #expect(result == .notInserted(.rejectedByApp))
        #expect(windowTitle(of: app)?.contains("got") != true)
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
        let tap = try listenDirectly()
        defer { CFMachPortInvalidate(tap) }
        handleEvents(for: 0.3)
        let letter: CGKeyCode = 0
        for key in [letter, escape] {
            try press(key, isDown: true, flags: nil)
            try press(key, isDown: false, flags: nil)
        }
        try press(61, isDown: false, flags: 0)
        try press(escape, isDown: true, flags: nil)
        try press(escape, isDown: false, flags: nil)
        note("a direct listener saw keys \(directlySeenKeys)")
        #expect(events == [.down, .otherKey, .escape, .up, .escape])
    }

    /// For comparison: another way to listen, without NSEvent.
    private func listenDirectly() throws -> CFMachPort {
        let tap = try #require(
            CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
                callback: { _, _, event, _ in
                    directlySeenKeys.append(event.getIntegerValueField(.keyboardEventKeycode))
                    return Unmanaged.passUnretained(event)
                }, userInfo: nil))
        CFRunLoopAddSource(
            CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        return tap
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
        note("opening \(bundle)")
        // Not waiting for it: if macOS asks a question, nobody would answer.
        try process.run()
        // The first start of an app on a fresh Mac is slow.
        for _ in 0..<80 {
            pause(0.25)
            if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundle {
                pause(1.5)
                note("\(bundle) is in front")
                return front
            }
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nothing"
        throw Unavailable(reason: "\(bundle) did not come to the front; \(front) is there")
    }

    private struct Unavailable: Error { let reason: String }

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
        let element = AXUIElementCreateApplication(app.processIdentifier)
        return attribute("AXFocusedUIElement", of: element).flatMap {
            attribute("AXValue", of: $0 as! AXUIElement) as? String
        }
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

/// Written by the listener on the main thread only.
private nonisolated(unsafe) var directlySeenKeys: [Int64] = []
