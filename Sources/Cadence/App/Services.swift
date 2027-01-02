import AppKit
import CadenceCore
import CadenceFormatting
import CadenceMac

/// Creates every part of Cadence and connects them. This is the only place that
/// knows which real microphone, engine and storage are in use.
@MainActor
final class Services {
    private let folder: AppFolder
    private let history: HistoryStore
    private let settings: SettingsStore
    private let vocabulary: VocabularyStore
    private let model: ModelStore
    private let formerModel: URL
    private let weights: PreparedWeights
    private let upgrade: ModelUpgrade
    private let microphone = Microphone()
    private let inserter: CursorInserter
    private let session: DictationSession
    private let monitor: HotkeyMonitor
    private let controller: DictationController
    private let files: FileTranscription
    private let updater: Updater
    private var loadingNames: Task<Void, Never>?
    private var statusMenu: StatusMenu?
    private var observers: [Any] = []
    private var hadAccessibility = false

    init(folder: AppFolder, history: HistoryStore) {
        self.folder = folder
        self.history = history
        settings = SettingsStore(directory: folder.url)
        let matcher = try? NameMatcher()
        let vocabulary = VocabularyStore(directory: folder.url, matcher: matcher)
        self.vocabulary = vocabulary
        let model = ModelStore(url: folder.model)
        self.model = model
        let engine = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/whisper_blood")
        let clock = SystemClock()
        formerModel = folder.formerModel
        let weights = PreparedWeights(
            executable: engine, model: model.url, fallback: formerModel, clock: clock)
        self.weights = weights
        upgrade = ModelUpgrade(store: model) { weights.prepareSoon() }

        inserter = CursorInserter(
            corrections: CorrectionWatcher(
                isKnownName: { matcher?.knows($0) ?? false }
            ) { correction in
                // Nothing is lost if this fails: the word can be corrected again.
                try? vocabulary.learn(correction)
            })

        var parts = DictationSession.Dependencies(
            microphone: microphone, inserter: inserter, history: history, clock: clock,
            startEngine: { try weights.startEngine() },
            cleanUp: { vocabulary.clean($0) })
        parts.clauseRules = ClauseRules(
            mayEnd: TranscriptFormatter.mayEndClause, join: TranscriptFormatter.joinClauses)
        parts.startOver = { [settings] in
            settings.current.clearsByVoice ? StartOver.split($0) : nil
        }
        // Without a matcher nothing would use the names, so the screen stays unread.
        if matcher != nil {
            let screen = ScreenReader()
            parts.beginCleanUp = { [settings, inserter] in
                let seen = screen.begin()
                let choices = settings.current
                return DictationText(
                    vocabulary: vocabulary, settings: choices, screen: seen,
                    fit: inserter.fitNext
                ).tidy
            }
        }
        session = DictationSession(parts)
        monitor = HotkeyMonitor(choice: settings.current.hotkey)
        let pill = Pill()
        let controller = DictationController(session: session, monitor: monitor, pill: pill)
        self.controller = controller
        // A cancelled dictation never reaches the inserter, so drop its text here.
        controller.didFinish = { [inserter] in inserter.forgetCursor() }
        files = FileTranscription(
            session: session, history: history, inserter: inserter, pill: pill,
            isDictating: { controller.isDictating })
        updater = Updater(
            workFolder: folder.update, isAutomatic: settings.current.updatesAutomatically
        ) { [session, files] in
            let isSessionBusy = await !session.isIdle
            return .init(
                isDictating: controller.isDictating,
                // A dropped file is also busy while it is being converted.
                isTranscribing: isSessionBusy || files.current != nil,
                hasOpenWindow: AppWindow.isAnyOpen, secondsLeftAlone: LastInput.secondsAgo)
        }
    }

    /// - Parameter opensSetup: false after an update, which must not interrupt anyone.
    func start(opensSetup: Bool) {
        controller.isReady = { [weak self] in
            guard let self else { return false }
            if facts.isReady { return true }
            setupWindow.show()
            return false
        }
        controller.start()
        // A file goes to the clipboard, so it needs the model and nothing else.
        files.isReady = { [weak self] in
            guard let self else { return false }
            if facts.hasModel { return true }
            setupWindow.show()
            return false
        }
        statusMenu = StatusMenu(
            .init(
                status: { [weak self] in self?.status ?? .needsSetup },
                lastText: { [history] in await history.entries().lazy.compactMap(\.text).first },
                openSetup: { [weak self] in self?.setupWindow.show() },
                openHistory: { [weak self] in self?.historyWindow.show() },
                openSettings: { [weak self] in self?.settingsWindow.show() },
                transcribeFiles: { [files] in files.transcribe($0) },
                transcribing: { [files] in files.current },
                cancelTranscription: { [files] in files.cancel() },
                modelUpgrade: { [upgrade] in upgrade.status },
                downloadModel: { [upgrade] in upgrade.downloadNow() }))
        observers.append(Permissions.onAccessibilityChange { [weak self] in self?.refresh() })
        observers.append(PeopleNames.onChange { [weak self] in self?.loadNames(after: .seconds(5)) })
        loadNames()
        refresh()
        if opensSetup, SetupStep.next(for: facts) != nil { setupWindow.show() }
        updater.start()
        if model.isInstalled {
            weights.prepareSoon()
        } else if hasFormerModel {
            upgrade.begin(isAutomatic: settings.current.updatesAutomatically)
        }
    }

    func showMostUsefulWindow() {
        if SetupStep.next(for: facts) != nil { setupWindow.show() } else { settingsWindow.show() }
    }

    /// Recordings are on disk from the start, so if something here is stuck,
    /// giving up after a while loses nothing: they are recovered at next launch.
    func finishBeforeQuitting() async {
        upgrade.stop()
        let work = Task { [session, inserter, updater, weights] in
            weights.stop()
            await session.quit()
            await inserter.returnClipboard()
            await updater.stop()
        }
        let (done, signal) = AsyncStream.makeStream(of: Void.self)
        Task { await work.value; signal.finish() }
        Task { try? await Task.sleep(for: .seconds(8)); signal.finish() }
        for await _ in done {}
    }

    // MARK: - State

    private var facts: SetupStep.Facts {
        let settings = settings.current
        return .init(
            hasStarted: settings.hasStartedSetup,
            hasMicrophone: Permissions.microphone == .granted,
            hasAccessibility: Permissions.hasAccessibility,
            hasAnsweredContacts: settings.hasSkippedContacts || PeopleNames.access != .notAsked,
            hasModel: model.isInstalled || hasFormerModel,
            hasFinished: settings.hasFinishedSetup)
    }

    private var hasFormerModel: Bool { FileManager.default.fileExists(atPath: formerModel.path) }

    private var status: StatusMenu.Status {
        facts.isReady ? .ready(key: monitor.choice.title) : .needsSetup
    }

    /// Call whenever a permission or the model may have changed.
    private func refresh() {
        let facts = facts
        if facts.hasAccessibility != hadAccessibility {
            hadAccessibility = facts.hasAccessibility
            if facts.hasAccessibility { monitor.start() } else { monitor.stop() }
        }
        if facts.hasMicrophone { microphone.prepare() }
        statusMenu?.updateIcon()
    }

    /// Contacts report a change several times in a row, hence the wait.
    private func loadNames(after wait: Duration = .zero) {
        loadingNames?.cancel()
        loadingNames = Task.detached(priority: .utility) { [vocabulary] in
            try? await Task.sleep(for: wait)
            // Without the list nothing would protect ordinary words, so names are
            // then left alone.
            guard !Task.isCancelled,
                let words = Bundle.main.url(forResource: "known-words", withExtension: "txt"),
                let names = try? PeopleNames.load(knownWords: words)
            else { return }
            vocabulary.setNames(names)
        }
    }

    private func requestContacts() async {
        await PeopleNames.requestAccess()
        loadNames()
    }

    // MARK: - Windows

    private lazy var setupWindow = makeSetupWindow()
    private lazy var settingsWindow = makeSettingsWindow()
    private lazy var historyWindow = makeHistoryWindow()

    private func makeSetupWindow() -> AppWindow {
        AppWindow(
            title: "Cadence Setup", size: NSSize(width: 520, height: 440)
        ) { [unowned self] in
            SetupView(model: SetupModel(setupActions), key: monitor.choice)
        }
    }

    private func makeSettingsWindow() -> AppWindow {
        AppWindow(
            title: "Cadence Settings", size: NSSize(width: 520, height: 420)
        ) { [unowned self] in
            SettingsView(
                general: generalActions, updater: updater, settings: settings, vocabulary: vocabulary,
                initialHotkey: monitor.choice)
        }
    }

    private func makeHistoryWindow() -> AppWindow {
        AppWindow(
            title: "History", size: NSSize(width: 560, height: 520), isResizable: true
        ) { [unowned self] in
            HistoryView(
                model: HistoryModel(store: history) { [session] in try await session.retry($0) })
        }
    }

    private var setupActions: SetupModel.Actions {
        .init(
            facts: { [unowned self] in facts },
            microphone: { Permissions.microphone },
            markStarted: { [settings] in try? settings.update { $0.hasStartedSetup = true } },
            requestMicrophone: { _ = await Permissions.requestMicrophone() },
            requestAccessibility: { Permissions.requestAccessibility() },
            requestContacts: { [unowned self] in await requestContacts() },
            skipContacts: { [settings] in try? settings.update { $0.hasSkippedContacts = true } },
            openSettings: { Permissions.openSettings($0) },
            download: { [model, weights] progress in
                try await ModelDownload(store: model).run(progress: progress)
                progress(1)
                // Without this, the first dictation would load the model the slow way.
                await weights.prepare()
            },
            factsChanged: { [unowned self] in refresh() },
            finish: { [unowned self] in
                try? settings.update { $0.hasFinishedSetup = true }
                refresh()
                setupWindow.close()
            })
    }

    private var generalActions: GeneralSettings.Actions {
        .init(
            setHotkey: { [unowned self] choice in
                monitor.choice = choice
                try settings.update { $0.hotkey = choice }
            },
            setAutomaticUpdates: { [unowned self] isOn in
                updater.setAutomatic(isOn)
                try settings.update { $0.updatesAutomatically = isOn }
            },
            requestContacts: { [unowned self] in await requestContacts() },
            showFiles: { NSWorkspace.shared.activateFileViewerSelecting($0) })
    }
}
