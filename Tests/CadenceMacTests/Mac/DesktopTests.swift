import AppKit
import CadenceCore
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
        #expect(await inserter.insert("Héllo 👋 world.") == .inserted)
        pause(1.5)
        // The cursor starts at the beginning of the document.
        #expect(text(of: app) == "Héllo 👋 world.Before. ")
        #expect(NSPasteboard.general.string(forType: .string) == "the user's own text")
    }

    /// Chromium is the reason for checking every insertion.
    @Test func textReachesChromeOnce() async throws {
        let folder = try ScratchFolder()
        let page = """
            <title>empty</title><textarea autofocus
            oninput="document.title = 'got:' + this.value + ':end'"></textarea>
            """
        try folder.write(page, to: "page.html")
        let app = try open(
            "com.google.Chrome", [folder.file("page.html").path],
            options: [
                "--no-first-run", "--no-default-browser-check", "--use-mock-keychain",
                "--user-data-dir=\(folder.file("profile").path)",
            ])
        defer { app.forceTerminate() }
        putOnClipboard("the user's own text")
        pause(3)

        let inserter = CursorInserter()
        for expected in ["One.", "One.One."] {
            #expect(await inserter.insert("One.") == .inserted)
            pause(1.5)
            #expect(windowTitle(of: app)?.contains("got:\(expected):end") == true,
                "title: \(windowTitle(of: app) ?? "none")")
        }
        #expect(NSPasteboard.general.string(forType: .string) == "the user's own text")
    }

    @Test func passwordFieldsStayEmpty() async throws {
        let folder = try ScratchFolder()
        let page = """
            <title>empty</title><input type=password autofocus
            oninput="document.title = 'got something'">
            """
        try folder.write(page, to: "page.html")
        let app = try open("com.apple.Safari", [folder.file("page.html").path])
        defer { app.forceTerminate() }
        pause(3)
        let result = await CursorInserter().insert("secret")
        pause(1)
        #expect(result == .notInserted(.rejectedByApp))
        #expect(windowTitle(of: app)?.contains("got") != true)
    }

    @Test func microphoneDeliversEverythingAndCanBeUsedAgain() async throws {
        guard let device = InputDevice.current else {
            print("Desktop test: this Mac has no microphone")
            return
        }
        print("Desktop test: microphone at \(device.sampleRate) Hz")
        let microphone = Microphone()
        microphone.prepare()
        for _ in 1...2 {
            let audio = try microphone.start()
            try await Task.sleep(for: .seconds(1))
            microphone.stop()
            var count = 0
            for try await samples in audio { count += samples.count }
            print("Desktop test: \(count) samples in about a second")
            #expect((8_000...24_000).contains(count))
        }
    }

    // MARK: - Helpers

    private func open(
        _ bundle: String, _ files: [String], options: [String] = []
    ) throws -> NSRunningApplication {
        try #require(AXIsProcessTrusted(), "These tests need Accessibility access")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-F", "-b", bundle] + files + (options.isEmpty ? [] : ["--args"] + options)
        try process.run()
        process.waitUntilExit()
        for _ in 0..<40 {
            pause(0.25)
            if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundle {
                pause(1.5)
                return front
            }
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nothing"
        throw Unavailable(reason: "\(bundle) did not come to the front; \(front) is there")
    }

    private struct Unavailable: Error { let reason: String }

    /// Lets macOS deliver news such as which app is in front.
    private func pause(_ seconds: Double) { RunLoop.main.run(until: Date() + seconds) }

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
