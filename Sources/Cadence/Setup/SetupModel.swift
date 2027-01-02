import CadenceMac
import Foundation
import Observation

/// Which setup page is showing, and what its button does.
@MainActor
@Observable
final class SetupModel {
    enum Download: Equatable {
        case notStarted
        case running(Double)
        case failed(String)
    }

    struct Actions {
        var facts: @MainActor () -> SetupStep.Facts
        var microphone: @MainActor () -> Permissions.Microphone
        var markStarted: @MainActor () -> Void
        var requestMicrophone: @MainActor () async -> Void
        var requestAccessibility: @MainActor () -> Void
        var requestContacts: @MainActor () async -> Void
        var skipContacts: @MainActor () -> Void
        var openSettings: @MainActor (Permissions.SettingsPage) -> Void
        var mode: @MainActor () -> DictationMode
        var download: @Sendable (@escaping @Sendable (Double) -> Void) async throws -> Void
        var factsChanged: @MainActor () -> Void
        var finish: @MainActor () -> Void
    }

    private(set) var step: SetupStep
    private(set) var isMicrophoneDenied: Bool
    /// The user has been sent to System Settings and Cadence is watching for it.
    var isWaitingForAccessibility = false
    var download = Download.notStarted
    var practiceText = ""
    /// Decides which file the download page fetches.
    private(set) var mode: DictationMode

    private let actions: Actions
    private var facts: SetupStep.Facts
    private var downloading: Task<Void, Never>?

    init(_ actions: Actions) {
        self.actions = actions
        let facts = actions.facts()
        self.facts = facts
        step = SetupStep.next(for: facts) ?? .tryIt
        isMicrophoneDenied = actions.microphone() == .denied
        mode = actions.mode()
    }

    /// Runs while the window is open, because macOS does not reliably say when a
    /// permission changes. Closing the window ends it.
    func watch() async {
        while !Task.isCancelled {
            refresh()
            try? await Task.sleep(for: .seconds(1))
        }
        downloading?.cancel()
    }

    private func refresh() {
        isMicrophoneDenied = actions.microphone() == .denied
        // A download under way is for the other mode, so it ends here. What has arrived
        // of it is kept.
        if actions.mode() != mode {
            mode = actions.mode()
            cancelDownload()
            download = .notStarted
        }
        // The model is there before it is ready. Stay until the download task is done.
        guard downloading == nil else { return }
        let latest = actions.facts()
        guard latest != facts else { return }
        facts = latest
        actions.factsChanged()
        step = SetupStep.next(for: latest) ?? .tryIt
    }

    // MARK: - Buttons

    func begin() {
        actions.markStarted()
        refresh()
    }

    func allowMicrophone() {
        guard !isMicrophoneDenied else { return actions.openSettings(.microphone) }
        Task {
            await actions.requestMicrophone()
            refresh()
        }
    }

    func allowAccessibility() {
        // The first time, macOS shows its own message with a button that leads
        // to the right page. After that it stays silent, so open the page.
        if isWaitingForAccessibility {
            actions.openSettings(.accessibility)
        } else {
            isWaitingForAccessibility = true
            actions.requestAccessibility()
        }
    }

    func allowContacts() {
        Task {
            await actions.requestContacts()
            refresh()
        }
    }

    func skipContacts() {
        actions.skipContacts()
        refresh()
    }

    func startDownload() {
        guard downloading == nil else { return }
        download = .running(0)
        downloading = Task {
            do {
                try await actions.download { progress in
                    Task { @MainActor [weak self] in self?.show(progress: progress) }
                }
            } catch {
                download = Task.isCancelled ? .notStarted : .failed(Self.explain(error))
            }
            downloading = nil
            refresh()
        }
    }

    /// What has arrived is kept, and the next attempt continues from there.
    func cancelDownload() { downloading?.cancel() }

    func finish() { actions.finish() }

    private func show(progress: Double) {
        if case .running = download { download = .running(progress) }
    }

    static func explain(_ error: any Error) -> String {
        switch error {
        case is URLError:
            "The connection was interrupted. Cadence will continue where it stopped."
        case is ModelStore.Failure:
            "The file arrived damaged. Please download it again."
        case ModelDownload.Failure.notEnoughSpace(let needed):
            "Cadence needs \(needed.formatted(.byteCount(style: .file))) of free space for this download. Free up some space, then try again."
        case is ModelDownload.Failure:
            "The download site isn't answering properly. Please try again later."
        default:
            "The file couldn't be saved. Check that this Mac has enough free space."
        }
    }
}
