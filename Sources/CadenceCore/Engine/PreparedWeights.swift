import Foundation
import Synchronization

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// Starts engines that read the speech model straight from a prepared file, and
/// looks after that file.
///
/// The file is a second copy of the model, laid out as the graphics processor
/// needs it. With it an engine uses far less memory. It is only ever a help: the
/// engine checks that it is complete and belongs to this model and this engine,
/// and loads the model the normal way if not. This class adds the rest:
///
/// - The file is made in the background, by a separate low-priority process, once
///   nothing has been dictated for a few seconds. Starting any engine ends that
///   process at once, and the work is done again later.
/// - It is checked byte for byte once each time Cadence starts, which also renews it
///   after an update of Cadence or the model.
/// - If an engine fails while using it, the file is deleted before anybody hears of
///   the failure. The next attempt therefore loads normally.
/// - Cadence tries once per launch, so that a full disk or a file that never fits
///   cannot cause the same work after every dictation.
/// - A second model can stand in while the chosen one is not ready: while it is not
///   downloaded and, for a large model, until its file is there, because loading it without
///   one is slow and needs much more memory. Nothing is prepared for the stand-in, but a
///   file it already has is used.
/// - The chosen model can be changed at any time. A dictation keeps the choice it
///   started with (`engineStarter`).
public final class PreparedWeights: Sendable {
    /// The chosen model and the one that may stand in for it.
    private struct Models {
        let model: URL
        let standIn: URL?
        /// The stand-in also serves until the model's prepared file is there.
        let waitsForFile: Bool

        var file: URL { PreparedWeights.file(for: model) }
    }

    /// What one engine was started with.
    private struct Choice {
        let model: URL
        /// Nil if the prepared file must not be used.
        let file: URL?
    }

    private struct State {
        var models: Models
        /// The file is missing, does not fit, or has not been checked since launch.
        var isNeeded = false
        /// An attempt ran to its end, well or badly.
        var hasTried = false
        /// Files that an engine failed with.
        var distrusted: Set<URL> = []
        var isClosed = false
        var runningEngines = 0
        var work: Task<Void, Never>?
    }

    static let quietTime = Duration.seconds(5)
    /// Never fill up somebody's disk to save memory.
    public static let spaceToLeave = 1_000_000_000

    /// Next to the model, under the model's name.
    public static func file(for model: URL) -> URL {
        model.deletingPathExtension().appendingPathExtension("prepared")
    }

    private let executable: URL
    private let clock: any DictationClock
    private let freeSpace: @Sendable (URL) -> Int?
    private let state: Mutex<State>

    /// - Parameters:
    ///   - standIn: the model to use while `model` is not ready. The file need not exist.
    ///   - waitsForFile: false if `model` loads fast enough without its prepared file.
    public convenience init(
        executable: URL, model: URL, standIn: URL? = nil, waitsForFile: Bool = true,
        clock: any DictationClock
    ) {
        self.init(
            executable: executable, model: model, standIn: standIn, waitsForFile: waitsForFile,
            clock: clock, freeSpace: Self.freeSpace)
    }

    init(
        executable: URL, model: URL, standIn: URL? = nil, waitsForFile: Bool = true,
        clock: any DictationClock, freeSpace: @escaping @Sendable (URL) -> Int?
    ) {
        self.executable = executable
        self.clock = clock
        self.freeSpace = freeSpace
        state = Mutex(
            State(models: Models(model: model, standIn: standIn, waitsForFile: waitsForFile)))
    }

    /// Changes which model new dictations use. A preparation of the former one ends at
    /// once, so that two models are never held in memory for it.
    public func use(model: URL, standIn: URL?, waitsForFile: Bool) {
        state.withLock { state in
            state.models = Models(model: model, standIn: standIn, waitsForFile: waitsForFile)
            state.work?.cancel()
            state.work = nil
            state.isNeeded = true
            state.hasTried = false
        }
        prepareWhenQuiet()
    }

    deinit { stop() }

    /// Call when Cadence starts and when a model was installed. Returns at once.
    public func prepareSoon() {
        state.withLock { state in
            state.isNeeded = true
            state.hasTried = false
            state.distrusted = []
        }
        prepareWhenQuiet()
    }

    /// The same, for somebody who is waiting. Returns when there is nothing more to wait
    /// for, whether or not the file could be made.
    public func prepare() async {
        prepareSoon()
        while let work = state.withLock({ $0.work }) { await work.value }
    }

    /// Ends a preparation that is under way. Call before Cadence quits.
    public func stop() {
        state.withLock { state in
            state.isClosed = true
            state.work?.cancel()
            state.work = nil
        }
    }

    /// Starts an engine. It comes before any preparation, which it interrupts.
    public func startEngine() throws -> EngineProcess {
        try startEngine(state.withLock { $0.models })
    }

    /// Starts engines for the model chosen now, whatever is chosen later.
    public func engineStarter() -> @Sendable () throws -> EngineProcess {
        let models = state.withLock { $0.models }
        return { try self.startEngine(models) }
    }

    private func startEngine(_ models: Models) throws -> EngineProcess {
        let choice = state.withLock { state in
            state.runningEngines += 1
            state.work?.cancel()
            state.work = nil
            let model = Self.modelToUse(of: models)
            let file = Self.file(for: model)
            return Choice(model: model, file: state.distrusted.contains(file) ? nil : file)
        }
        do {
            return try EngineProcess(
                executable: executable, model: choice.model, prepared: choice.file, clock: clock
            ) { [weak self] reason, weights in
                self?.engineEnded(reason, weights, usedFile: choice.file)
            }
        } catch {
            engineEnded(.stopped, nil, usedFile: nil)
            throw error
        }
    }

    /// The stand-in, as long as it is there and the chosen model is not ready.
    private static func modelToUse(of models: Models) -> URL {
        let isThere = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        guard let standIn = models.standIn, isThere(standIn) else { return models.model }
        // A distrusted file is deleted, so this also covers a model that made an engine fail.
        let isReady = isThere(models.model) && (!models.waitsForFile || isThere(models.file))
        return isReady ? models.model : standIn
    }

    private func engineEnded(_ reason: EngineError, _ weights: EngineWeights?, usedFile: URL?) {
        let isUseless = state.withLock { state in
            state.runningEngines -= 1
            guard let usedFile else { return false }
            if weights == .copied {
                // Missing, or made for another model or engine.
                if usedFile == state.models.file { state.isNeeded = !state.hasTried }
                return true
            }
            // Perhaps the file had nothing to do with it, but finding out is not
            // worth a single lost dictation.
            guard reason != .stopped else { return false }
            state.distrusted.insert(usedFile)
            return true
        }
        if isUseless, let usedFile { try? FileManager.default.removeItem(at: usedFile) }
        prepareWhenQuiet()
    }

    // MARK: - Preparing

    private func prepareWhenQuiet() {
        state.withLock { state in
            let models = state.models
            guard state.isNeeded, !state.distrusted.contains(models.file), !state.isClosed,
                state.runningEngines == 0, state.work == nil
            else { return }
            state.work = Task.detached(priority: .utility) { [weak self, clock] in
                guard (try? await clock.sleep(for: Self.quietTime)) != nil else { return }
                await self?.makeFile(for: models)
                self?.finishedPreparing()
            }
        }
    }

    private func finishedPreparing() {
        state.withLock { state in
            // Interrupted by an engine, so it is still needed.
            guard !Task.isCancelled else { return }
            state.isNeeded = false
            state.hasTried = true
            state.work = nil
        }
    }

    private func makeFile(for models: Models) async {
        let (model, file) = (models.model, models.file)
        guard FileManager.default.fileExists(atPath: model.path) else { return }
        removeOldFiles(keeping: models)
        guard hasRoom(for: model) else { return }
        let run = Preparation(executable: executable, model: model, file: file)
        await withTaskCancellationHandler {
            await run.finish()
        } onCancel: {
            run.cancel()
        }
        excludeFromBackup(file)
    }

    /// Whatever was prepared for a model that Cadence no longer uses.
    private func removeOldFiles(keeping models: Models) {
        let folder = models.file.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let used = [models.file, models.standIn.map(Self.file)].map { $0?.lastPathComponent }
        for name in names where !used.contains(name) {
            guard name.hasSuffix(".prepared") || name.hasSuffix(".prepared.partial") else { continue }
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// The engine writes a complete new file before it replaces the old one.
    private func hasRoom(for model: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: model.path)
        guard let size = (attributes?[.size] as? NSNumber)?.intValue,
            let free = freeSpace(model.deletingLastPathComponent())
        else { return false }
        // The file of a large model also holds what the engine made of silence, which is
        // a little less than a third of the model.
        return free >= size + size / 3 + Self.spaceToLeave
    }

    /// In bytes. Nil if the system does not say.
    public static func freeSpace(at folder: URL) -> Int? {
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: folder.path)
        return (attributes?[.systemFreeSize] as? NSNumber)?.intValue
    }

    /// It can be made again at any time.
    private func excludeFromBackup(_ file: URL) {
        #if canImport(Darwin)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var file = file
            try? file.setResourceValues(values)
        #endif
    }
}

/// One run of `whisper_blood prepare`. The engine gives the file its name only
/// once it is complete, so ending the process at any moment is safe.
///
/// `@unchecked Sendable`: the process is only touched while `isCancelled` is locked.
private final class Preparation: @unchecked Sendable {
    private let process = Process()
    private let isCancelled = Mutex(false)

    init(executable: URL, model: URL, file: URL) {
        process.executableURL = executable
        process.arguments = ["prepare", model.path, file.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // Behind everything a person is waiting for, also when using the disk.
        process.qualityOfService = .utility
    }

    /// Runs the process and returns when it is gone, whatever came of it.
    func finish() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let hasStarted = isCancelled.withLock { isCancelled in
                guard !isCancelled else { return false }
                process.terminationHandler = { _ in done.resume() }
                return (try? process.run()) != nil
            }
            if !hasStarted { done.resume() }
        }
    }

    func cancel() {
        isCancelled.withLock { isCancelled in
            isCancelled = true
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}
