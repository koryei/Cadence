import AppKit
import CadenceCleanup
import CadenceCore
import CadenceMac
import SwiftUI
import Testing

@testable import Cadence

/// Draws every screen into a PNG so that the design can be looked at without a
/// Mac. Runs only when `CADENCE_SCREENSHOTS` names a folder.
@MainActor
@Suite(.serialized, .enabled(if: screenshotFolder != nil))
struct Screenshots {
    init() {
        Brand.prepare(
            fonts: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("../../packaging/fonts"))
    }

    @Test func pill() throws {
        let messages: [(String, DictationState)] = [
            ("inserted", .inserted), ("no-field", .savedToHistoryOnly(.insertionFailed(.noTextField))),
            ("not-transcribed", .failed(.notTranscribed)),
            ("cancelled", .savedToHistoryOnly(.cancelled)), ("not-ready", .failed(.microphoneNotReady)),
        ]
        for scheme in Appearance.allCases {
            let model = PillModel()
            model.phase = .preparing
            try draw(PillView(model: model), "pill-0-preparing", scheme)
            model.isSlowToStart = true
            try draw(PillView(model: model), "pill-0-preparing-slowly", scheme)
            model.phase = .listening
            for step in 0..<PillModel.barCount {
                model.add(level: abs(sin(Float(step) * 0.9)) * (0.3 + 0.6 * abs(sin(Float(step) * 0.23))))
            }
            // Build servers have Reduce Motion and Reduce Transparency switched on.
            let full = PillContent(model: model, reduceMotion: false)
            try draw(full, "pill-1-listening", scheme)
            try draw(PillView(model: model), "pill-1-listening-reduced", scheme)
            model.isHandsFree = true
            try draw(PillView(model: model), "pill-2-hands-free", scheme)
            model.phase = .processing
            try draw(PillView(model: model), "pill-3-processing", scheme)
            for (name, state) in messages {
                model.phase = .message(try #require(PillMessage(state, cancellation: nil)))
                try draw(PillView(model: model), "pill-4-\(name)", scheme)
            }
        }
    }

    @Test func setup() throws {
        var facts = SetupStep.Facts(
            hasStarted: false, hasMicrophone: false, hasAccessibility: false,
            hasAnsweredContacts: false, hasModel: false, hasFinished: false)
        try drawSetup("setup-1-welcome", facts)
        facts.hasStarted = true
        try drawSetup("setup-2-microphone", facts)
        facts.hasMicrophone = true
        try drawSetup("setup-3-accessibility", facts)
        try drawSetup("setup-3-accessibility-waiting", facts) { $0.isWaitingForAccessibility = true }
        facts.hasAccessibility = true
        try drawSetup("setup-3-contacts", facts)
        facts.hasAnsweredContacts = true
        try drawSetup("setup-4-model", facts)
        try drawSetup("setup-4-model-downloading", facts) { $0.download = .running(0.42) }
        try drawSetup("setup-4-model-preparing", facts) { $0.download = .running(1) }
        try drawSetup("setup-4-model-failed", facts) {
            $0.download = .failed("The connection was interrupted. Cadence will continue where it stopped.")
        }
        try drawSetup("setup-4-model-ultra-fast", facts, mode: .ultraFast)
        facts.hasModel = true
        try drawSetup("setup-5-try-it", facts) {
            $0.practiceText = "Let's meet on Thursday at ten, and bring the drawings."
        }
    }

    @Test func settingsAndHistory() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let vocabulary = VocabularyStore(directory: folder)
        let settings = SettingsStore(directory: folder)
        try settings.update {
            $0.isCasualInChat = true
            $0.styleChoices = [
                StyleChoice(bundleID: "com.apple.Notes", appName: "Notes", style: .plain),
                StyleChoice(bundleID: "md.obsidian", appName: "Obsidian", style: .code),
            ]
        }
        let modeSwitch = ModeSwitch(settings: settings) { _ in }
        let actions = GeneralSettings.Actions(
            modeSwitch: modeSwitch, setHotkey: { _ in }, setAutomaticUpdates: { _ in }, requestContacts: {}, showFiles: { _ in })
        // Never started, so it does not use the network.
        func updater(_ status: UpdateStatus = .upToDate) -> Updater {
            Updater(workFolder: folder, isAutomatic: true, status: status) {
                .init(isDictating: false, isTranscribing: false, hasOpenWindow: true, secondsLeftAlone: 0)
            }
        }
        for scheme in Appearance.windows {
            try draw(
                SettingsView(
                    general: actions, updater: updater(), settings: settings, vocabulary: vocabulary,
                    initialHotkey: .rightOption, page: .dictionary), "settings-dictionary-empty",
                scheme, 520, 420)
        }
        try vocabulary.setDictionary([
            DictionaryEntry(written: "Siobhan", heardAs: ["shiv on", "chevonne"]),
            DictionaryEntry(written: "PostgreSQL", heardAs: ["post gress"]),
        ])
        try vocabulary.setSnippets([
            Snippet(trigger: "my address", expansion: "12 Harbour Road, Bergen")
        ])

        let past = folder.appendingPathComponent("History")
        try writeHistory(to: past)
        let store = try HistoryStore(directory: past)
        let history = HistoryModel(store: store, retry: { _ in throw CancellationError() })
        await history.search("")

        for scheme in Appearance.windows {
            let ready = UpdateStatus.ready(try #require(AppVersion("1.2.0")))
            for (name, status) in [("", UpdateStatus.upToDate), ("-update-ready", ready)] {
                // Taller than the real window, so that every setting is in the picture.
                try draw(
                    SettingsView(
                        general: actions, updater: updater(status), settings: settings, vocabulary: vocabulary,
                        initialHotkey: .rightOption), "settings-general\(name)", scheme, 520, 760)
            }
            for page in [SettingsView.Page.writing, .dictionary, .snippets] {
                try draw(
                    SettingsView(
                        general: actions, updater: updater(), settings: settings, vocabulary: vocabulary,
                        initialHotkey: .rightOption, page: page), "settings-\(page)", scheme, 520, page == .writing ? 640 : 420)
            }
            try modeSwitch.choose(.ultraFast)
            try draw(
                SettingsView(
                    general: actions, updater: updater(), settings: settings, vocabulary: vocabulary,
                    initialHotkey: .rightOption), "settings-general-ultra-fast", scheme, 520, 760)
            try draw(HistoryView(model: history), "history", scheme, 560, 520)
        }
    }

    // MARK: - Helpers

    enum Appearance: String, CaseIterable {
        case light, dark
        /// The windows are always dark. The pill lies on whatever the person has open.
        static let windows: [Appearance] = [.dark]
        var native: NSAppearance? { NSAppearance(named: self == .light ? .aqua : .darkAqua) }
    }

    private func drawSetup(
        _ name: String, _ facts: SetupStep.Facts, mode: DictationMode = .standard,
        prepare: (SetupModel) -> Void = { _ in }
    ) throws {
        for scheme in Appearance.windows {
            let model = SetupModel(
                .init(
                    facts: { facts }, microphone: { .notAsked }, markStarted: {},
                    requestMicrophone: {}, requestAccessibility: {}, requestContacts: {},
                    skipContacts: {}, openSettings: { _ in },
                    mode: { mode }, download: { _ in }, factsChanged: {}, finish: {}))
            prepare(model)
            try draw(SetupView(model: model, key: .rightOption), name, scheme, 520, 440)
        }
    }

    private func draw(
        _ view: some View, _ name: String, _ scheme: Appearance, _ width: CGFloat = 460,
        _ height: CGFloat = 96
    ) throws {
        let folder = try #require(screenshotFolder)
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: width, height: height),
            styleMask: height > 100 ? [.titled, .closable] : [.borderless], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = scheme.native
        window.backgroundColor = height > 100 ? NSColor(Brand.ink) : (scheme == .light ? .white : .darkGray)
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.contentView = NSHostingView(rootView: view.branded())
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // The liquid needs a moment: its shader is compiled when a window opens.
        RunLoop.main.run(until: Date() + (height > 100 ? 1.2 : 0.4))
        defer { window.close() }
        // Content that cannot fit stretches its window, as it would in the app.
        let content = try #require(window.contentView)
        #expect(content.frame.height < height + 50, "\(name) stretched its window")

        let file = folder.appendingPathComponent("\(name)-\(scheme.rawValue).png")
        // The real screen shows glass and shadows, which drawing into memory
        // does not. It needs a permission the build server may lack.
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", file.path]
        try? capture.run()
        capture.waitUntilExit()
        if capture.terminationStatus == 0, FileManager.default.fileExists(atPath: file.path) { return }

        let image = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: image)
        try image.representation(using: .png, properties: [:])?.write(to: file)
    }

    private func writeHistory(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let samples: [(HistoryEntry.Outcome, String?, Double)] = [
            (.inserted, "Let's meet on Thursday at ten, and bring the drawings.", 4.2),
            (.saved, "Remind me to call the landlord about the heating before the weekend.", 6.1),
            (.notTranscribed, nil, 11.8),
            (.cancelled, nil, 2.4),
            (.inserted, "The second draft reads much better. I would still cut the introduction, because it repeats what the summary already says and most people will skip it.", 12.3),
        ]
        for (index, sample) in samples.enumerated() {
            var entry = HistoryEntry(
                id: UUID(), date: Date() - Double(index) * 4_000, duration: sample.2,
                outcome: sample.0)
            entry.text = sample.1
            if index == 1 { entry.discardedText = "Remind me to call the plumber. Scratch that." }
            let file = folder.appendingPathComponent(entry.id.uuidString)
            try JSONEncoder().encode(entry).write(to: file.appendingPathExtension("json"))
            if sample.1 == nil {
                try Data(count: 1_044).write(to: file.appendingPathExtension("wav"))
            }
        }
    }
}

private let screenshotFolder = ProcessInfo.processInfo.environment["CADENCE_SCREENSHOTS"]
    .map { URL(fileURLWithPath: $0) }
