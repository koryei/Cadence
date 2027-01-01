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
/// - Until the file is there, engines use the model of an older version, if there is one.
///   It is less accurate, but starts at once: a large model without its prepared file is
///   slow to load and needs much more memory. Nothing is prepared for the older model, but
///   a file it already has is used.
public final class PreparedWeights: Sendable {
    /// What one engine was started with.
    private struct Choice {
        let model: URL
        /// Nil if the prepared file must not be used.
        let file: URL?
    }

    private struct State {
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
    private let model: URL
    private let file: URL
    private let fallback: URL?
    private let clock: any DictationClock
    private let freeSpace: @Sendable (URL) -> Int?
    private let state = Mutex(State())

    /// - Parameter fallback: the model of an older version. The file need not exist.
    public convenience init(
        executable: URL, model: URL, fallback: URL? = nil, clock: any DictationClock
    ) {
        self.init(
            executable: executable, model: model, fallback: fallback, clock: clock,
            freeSpace: Self.freeSpace)
    }

    init(
        executable: URL, model: URL, fallback: URL? = nil, clock: any DictationClock,
        freeSpace: @escaping @Sendable (URL) -> Int?
    ) {
        self.executable = executable
        self.model = model
        self.fallback = fallback
        self.clock = clock
        self.freeSpace = freeSpace
        file = Self.file(for: model)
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
        let choice = state.withLock { state in
            state.runningEngines += 1
            state.work?.cancel()
            state.work = nil
            let model = modelToUse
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

    /// The fallback, as long as it is there and the real model is not ready.
    private var modelToUse: URL {
        let isThere = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        guard let fallback, isThere(fallback) else { return model }
        // A distrusted file is deleted, so this also covers a model that made an engine fail.
        return isThere(model) && isThere(file) ? model : fallback
    }

    private func engineEnded(_ reason: EngineError, _ weights: EngineWeights?, usedFile: URL?) {
        let isUseless = state.withLock { state in
            state.runningEngines -= 1
            guard let usedFile else { return false }
            if weights == .copied {
                // Missing, or made for another model or engine.
                if usedFile == file { state.isNeeded = !state.hasTried }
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
            guard state.isNeeded, !state.distrusted.contains(file), !state.isClosed, state.runningEngines == 0,
                state.work == nil
            else { return }
            state.work = Task.detached(priority: .utility) { [weak self, clock] in
                guard (try? await clock.sleep(for: Self.quietTime)) != nil else { return }
                await self?.makeFile()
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

    private func makeFile() async {
        guard FileManager.default.fileExists(atPath: model.path) else { return }
        removeOldFiles()
        guard hasRoom else { return }
        let run = Preparation(executable: executable, model: model, file: file)
        await withTaskCancellationHandler {
            await run.finish()
        } onCancel: {
            run.cancel()
        }
        excludeFromBackup()
    }

    /// Whatever was prepared for a model that Cadence no longer uses.
    private func removeOldFiles() {
        let folder = file.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let used = [file, fallback.map(Self.file)].map { $0?.lastPathComponent }
        for name in names where !used.contains(name) {
            guard name.hasSuffix(".prepared") || name.hasSuffix(".prepared.partial") else { continue }
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// The engine writes a complete new file before it replaces the old one.
    private var hasRoom: Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: model.path)
        guard let size = (attributes?[.size] as? NSNumber)?.intValue,
            let free = freeSpace(file.deletingLastPathComponent())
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
    private func excludeFromBackup() {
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
