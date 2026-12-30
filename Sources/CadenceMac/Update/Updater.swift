import AppKit
import Observation

/// Keeps Cadence up to date without anyone noticing.
///
/// ```
/// look for a new version -> download, check, copy -> wait for a quiet moment
///        ^                                                   |
///        +---------- a day later ----------        change places, restart
/// ```
///
/// All of it happens in one task, one step after the other, so that two steps can
/// never get in each other's way.
@MainActor
@Observable
public final class Updater {
    /// Tells the new version that it replaces one that is still closing.
    public static let restartArgument = "--after-update"

    public static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    private static let firstLook = Duration.seconds(60)
    private static let timeBetweenLooks = Duration.seconds(24 * 60 * 60)

    public private(set) var status: UpdateStatus
    public private(set) var isAutomatic: Bool

    private let workFolder: URL
    private let activity: @MainActor () async -> RestartRules.Activity
    private var work: Task<Void, Never>?
    private var prepared: PreparedUpdate?

    /// - Parameters:
    ///   - workFolder: a private folder that nothing else uses.
    ///   - activity: what the person and Cadence are doing right now.
    public init(
        workFolder: URL, isAutomatic: Bool, status: UpdateStatus = .notChecked,
        activity: @escaping @MainActor () async -> RestartRules.Activity
    ) {
        self.workFolder = workFolder
        self.isAutomatic = isAutomatic
        self.status = status
        self.activity = activity
    }

    // MARK: - What the app calls

    public func start() {
        replaceWork { [self] in
            guard let installer = await findInstaller() else { return }
            await offMain { installer.cleanUp() }
            await keepUpToDate(firstLook: Self.firstLook)
        }
    }

    public func setAutomatic(_ isOn: Bool) {
        isAutomatic = isOn
        replaceWork { [self] in
            if isOn { return await keepUpToDate(firstLook: Self.firstLook) }
            await discard()
            if case .unavailable = status { return }
            status = .notChecked
        }
    }

    public func checkNow() {
        status = .checking
        replaceWork { [self] in await keepUpToDate(firstLook: .zero, isAskedFor: true) }
    }

    /// The version that is downloaded, checked and waiting for a word from the person.
    public var installableVersion: AppVersion? {
        switch status {
        case .ready(let version): return version
        case .waitingToInstall(let version): return version
        default: return nil
        }
    }

    /// Installs the newest version straight away, because the person asked for it.
    ///
    /// The automatic path waits until Cadence is left alone. This one does not: its
    /// windows close with it. It still refuses to cut off a dictation, because no
    /// word may be lost to an update.
    public func updateNow() {
        replaceWork { [self] in
            if prepared == nil {
                status = .checking
                await look(waitsForConnection: false)
            }
            guard let prepared else { return }
            guard RestartRules.canInstallNow(await activity()) else {
                status = .waitingToInstall(prepared.version)
                // The automatic path picks it up as soon as the words are written.
                await keepUpToDate(firstLook: .seconds(5))
                return
            }
            await restart(into: prepared)
        }
    }

    /// Call before quitting.
    public func stop() async {
        work?.cancel()
        await work?.value
        await discard()
    }

    // MARK: - Steps

    /// Cancels what is going on and waits until it has really stopped.
    private func replaceWork(with next: @escaping @MainActor () async -> Void) {
        let previous = work
        previous?.cancel()
        work = Task {
            await previous?.value
            if !Task.isCancelled { await next() }
        }
    }

    /// Runs until Cadence quits. Between its few steps it only sleeps, so it costs
    /// nothing while there is nothing to do.
    private func keepUpToDate(firstLook delay: Duration, isAskedFor: Bool = false) async {
        guard isAutomatic || isAskedFor else { return }
        try? await Task.sleep(for: delay)
        await look(waitsForConnection: !isAskedFor)
        var nextLook = ContinuousClock.now + Self.timeBetweenLooks
        while !Task.isCancelled {
            if let prepared {
                if let wait = RestartRules.wait(for: await activity()) {
                    // This clock stops while the Mac sleeps. Otherwise Cadence would
                    // restart just as someone opens the lid.
                    try? await Task.sleep(
                        for: .seconds(wait), tolerance: .seconds(10), clock: .suspending)
                } else {
                    await restart(into: prepared)
                }
            } else if isAutomatic {
                try? await Task.sleep(
                    until: nextLook, tolerance: .seconds(60 * 60), clock: .continuous)
            } else {
                return
            }
            if isAutomatic, ContinuousClock.now >= nextLook {
                await look(waitsForConnection: true)
                nextLook = ContinuousClock.now + Self.timeBetweenLooks
            }
        }
    }

    /// Finds the newest version and gets it ready.
    private func look(waitsForConnection: Bool) async {
        guard !Task.isCancelled, let installer = await findInstaller() else { return }
        do {
            let site = UpdateDownload(waitsForConnection: waitsForConnection)
            guard let newest = try await site.newest(after: prepared?.version ?? installer.version)
            else {
                status = prepared.map { .ready($0.version) } ?? .upToDate
                return
            }
            await discard()
            let image = try await offMain { try installer.imageFile() }
            try await site.save(newest, to: image)
            prepared = try await offMain { try installer.prepare(image, version: newest.version) }
            status = .ready(newest.version)
        } catch {
            // What is ready stays ready, even if the site cannot be reached today.
            if let prepared {
                status = .ready(prepared.version)
            } else if !Task.isCancelled {
                status = .failed(error as? UpdateFailure ?? .notReplaced)
            } else if status == .checking {
                status = .notChecked
            }
        }
    }

    private func restart(into update: PreparedUpdate) async {
        do {
            try await offMain { try update.install() }
            let hasStarted = try await open(Bundle.main.bundleURL, insteadOf: update)
            // Someone is using Cadence after all. Their words come first.
            guard hasStarted else { return }
            prepared = nil
            work?.cancel()
            // Not directly from here: quitting waits for other work on this same
            // queue, which could not run before this step has ended.
            RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        } catch {
            let failure = error as? UpdateFailure ?? .notReplaced
            await discard()
            status = .failed(failure)
            // macOS tells the person each time it blocks this, so do not keep trying.
            if failure == .blockedByMacOS { work?.cancel() }
        }
    }

    /// Opens the new version, which waits until this one has closed. If it does not
    /// even start, or this one is needed after all, the old version goes back.
    /// - Returns: whether this version should close now.
    private func open(_ app: URL, insteadOf update: PreparedUpdate) async throws -> Bool {
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = true
        options.activates = false
        options.addsToRecentItems = false
        options.arguments = [Self.restartArgument]
        let new = try? await NSWorkspace.shared.openApplication(at: app, configuration: options)
        // Long enough to notice an app that crashes at once.
        try? await Task.sleep(for: .seconds(2))
        let isRunning = new.map { !$0.isTerminated } ?? false
        let isNeeded = await activity().isBusy || Task.isCancelled
        if isRunning, !isNeeded { return true }

        // It has only been waiting, so nothing is lost by stopping it.
        new?.forceTerminate()
        try await offMain { try update.undo() }
        guard isRunning else { throw UpdateFailure.notReplaced }
        return false
    }

    // MARK: - Helpers

    /// Says in Settings why, if this copy of Cadence cannot be updated.
    private func findInstaller() async -> UpdateInstaller? {
        let (app, version, folder) = (Bundle.main.bundleURL, Self.currentVersion, workFolder)
        do {
            return try await offMain {
                try UpdateInstaller(
                    app: app, identity: .ofRunningApp(), version: AppVersion(version),
                    workFolder: folder)
            }
        } catch {
            status = .unavailable(error as? UpdateObstacle ?? .developmentBuild)
            return nil
        }
    }

    private func discard() async {
        guard let update = prepared else { return }
        prepared = nil
        await offMain { update.discard() }
    }

    /// Files and signatures take a moment, and the interface must not wait for them.
    private func offMain<Result: Sendable>(
        _ step: @escaping @Sendable () throws -> Result
    ) async throws -> Result {
        try await Task.detached(priority: .utility, operation: step).value
    }

    private func offMain(_ step: @escaping @Sendable () -> Void) async {
        await Task.detached(priority: .utility, operation: step).value
    }
}
