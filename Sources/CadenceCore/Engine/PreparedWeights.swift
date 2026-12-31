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
public final class PreparedWeights: Sendable {
    private struct State {
        /// The file is missing, does not fit, or has not been checked since launch.
        var isNeeded = false
        /// An attempt ran to its end, well or badly.
        var hasTried = false
        /// An engine failed while using the file.
        var isDistrusted = false
        var isClosed = false
        var runningEngines = 0
        var work: Task<Void, Never>?
    }

    static let quietTime = Duration.seconds(5)
    /// Never fill up somebody's disk to save memory.
    static let spaceToLeave = 1_000_000_000

    /// Next to the model, under the model's name.
    public static func file(for model: URL) -> URL {
        model.deletingPathExtension().appendingPathExtension("prepared")
    }

    private let executable: URL
    private let model: URL
    private let file: URL
    private let clock: any DictationClock
    private let freeSpace: @Sendable (URL) -> Int?
    private let state = Mutex(State())

    public convenience init(executable: URL, model: URL, clock: any DictationClock) {
        self.init(executable: executable, model: model, clock: clock, freeSpace: Self.freeSpace)
    }

    init(
        executable: URL, model: URL, clock: any DictationClock,
        freeSpace: @escaping @Sendable (URL) -> Int?
    ) {
        self.executable = executable
        self.model = model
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
            state.isDistrusted = false
        }
        prepareWhenQuiet()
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
        let usable = state.withLock { state -> URL? in
            state.runningEngines += 1
            state.work?.cancel()
            state.work = nil
            return state.isDistrusted ? nil : file
        }
        do {
            return try EngineProcess(
                executable: executable, model: model, prepared: usable, clock: clock
            ) { [weak self] reason, weights in
                self?.engineEnded(reason, weights, usedFile: usable != nil)
            }
        } catch {
            engineEnded(.stopped, nil, usedFile: false)
            throw error
        }
    }

    private func engineEnded(_ reason: EngineError, _ weights: EngineWeights?, usedFile: Bool) {
        let isUseless = state.withLock { state in
            state.runningEngines -= 1
            guard usedFile else { return false }
            if weights == .copied {
                // Missing, or made for another model or engine.
                state.isNeeded = !state.hasTried
                return true
            }
            // Perhaps the file had nothing to do with it, but finding out is not
            // worth a single lost dictation.
            guard reason != .stopped else { return false }
            state.isDistrusted = true
            return true
        }
        if isUseless { try? FileManager.default.removeItem(at: file) }
        prepareWhenQuiet()
    }

    // MARK: - Preparing

    private func prepareWhenQuiet() {
        state.withLock { state in
            guard state.isNeeded, !state.isDistrusted, !state.isClosed, state.runningEngines == 0,
                state.work == nil
            else { return }
            state.work = Task.detached(priority: .utility) { [weak self, clock] in
                guard (try? await clock.sleep(for: Self.quietTime)) != nil else { return }
                await self?.prepare()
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

    private func prepare() async {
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
        for name in names where name != file.lastPathComponent {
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
        return free >= size + Self.spaceToLeave
    }

    private static func freeSpace(at folder: URL) -> Int? {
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
