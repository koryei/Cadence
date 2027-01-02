import AppKit
import CadenceMac
import Testing

@testable import Cadence

@MainActor
struct ModeTests {
    private final class Chosen {
        var mode = DictationMode.standard
        var upgrade = ModelUpgrade.Status.notNeeded
    }

    private func menu(_ chosen: Chosen) -> (StatusMenu, NSMenu) {
        let status = StatusMenu(
            .init(
                status: { .ready(key: "Right Option") }, lastText: { nil }, openSetup: {},
                openHistory: {}, openSettings: {}, transcribeFiles: { _ in }, transcribing: { nil },
                cancelTranscription: {}, mode: { chosen.mode }, chooseMode: { chosen.mode = $0 },
                modelUpgrade: { chosen.upgrade }, downloadModel: {}))
        let menu = NSMenu()
        status.menuNeedsUpdate(menu)
        return (status, menu)
    }

    @Test func theMenuShowsTheChosenModeAndChangesIt() throws {
        let chosen = Chosen()
        let (status, menu) = menu(chosen)
        let standard = try #require(menu.item(withTitle: "Default"))
        let fast = try #require(menu.item(withTitle: "Ultra Fast"))
        #expect(standard.state == .on)
        #expect(fast.state == .off)

        NSApplication.shared.sendAction(try #require(fast.action), to: fast.target, from: fast)
        #expect(chosen.mode == .ultraFast)
        status.menuNeedsUpdate(menu)
        #expect(menu.item(withTitle: "Ultra Fast")?.state == .on)
        #expect(menu.item(withTitle: "Default")?.state == .off)
    }

    /// People choose between two modes and never meet the models behind them.
    @Test func theMenuNeverNamesAModel() {
        for mode in DictationMode.allCases {
            for upgrade: ModelUpgrade.Status in [
                .offered, .downloading(0.4), .waitingForConnection, .failed("No space"),
            ] {
                let chosen = Chosen()
                (chosen.mode, chosen.upgrade) = (mode, upgrade)
                let (_, menu) = menu(chosen)
                let text = menu.items.map { "\($0.title) \($0.subtitle ?? "")" }.joined(separator: " ")
                // The download is offered under the chosen mode's name.
                #expect(text.lowercased().contains("\(mode.title.lowercased()) mode"), "\(text)")
                for word in ["model", "turbo", "base"] {
                    #expect(!text.lowercased().contains(word), "\(text)")
                }
            }
        }
    }

    /// Setup must not go on fetching the large file once Ultra Fast is chosen.
    @Test(.timeLimit(.minutes(1))) func switchingModesEndsTheSetupDownload() async {
        let chosen = Chosen()
        let facts = SetupStep.Facts(
            hasStarted: true, hasMicrophone: true, hasAccessibility: true,
            hasAnsweredContacts: true, hasModel: false, hasFinished: false)
        let model = SetupModel(
            .init(
                facts: { facts }, microphone: { .granted }, markStarted: {},
                requestMicrophone: {}, requestAccessibility: {}, requestContacts: {},
                skipContacts: {}, openSettings: { _ in }, mode: { chosen.mode },
                download: { _ in try await Task.sleep(for: .seconds(600)) }, factsChanged: {},
                finish: {}))
        let watching = Task { await model.watch() }
        defer { watching.cancel() }
        model.startDownload()
        #expect(model.download == .running(0))

        chosen.mode = .ultraFast
        while model.download != .notStarted { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(model.mode == .ultraFast)
    }

    @Test func choosingAModeSavesItAndAppliesItOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var applied: [DictationMode] = []
        let modes = ModeSwitch(settings: SettingsStore(directory: folder)) { applied.append($0) }
        try modes.choose(.standard)
        try modes.choose(.ultraFast)
        try modes.choose(.ultraFast)
        #expect(applied == [.ultraFast])
        #expect(SettingsStore(directory: folder).current.mode == .ultraFast)
    }
}
