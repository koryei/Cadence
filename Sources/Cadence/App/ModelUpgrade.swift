import CadenceCore
import CadenceMac
import Foundation

/// Fetches the chosen mode's speech model for somebody who so far has only the other
/// mode's: after an update from an older version, or after switching modes. Dictation goes
/// on with the model that is there until the new one is ready.
///
/// New users never need this: setup downloads the model while they watch.
@MainActor
final class ModelUpgrade {
    enum Status: Equatable {
        case notNeeded
        /// Not started, because the person has switched off automatic downloads.
        case offered
        case downloading(Double)
        case waitingForConnection
        case failed(String)
    }

    private static let timeBetweenAttempts = Duration.seconds(10 * 60)

    private(set) var status = Status.notNeeded
    private let store: ModelStore
    private let whenInstalled: @MainActor () -> Void
    private var work: Task<Void, Never>?

    init(store: ModelStore, whenInstalled: @escaping @MainActor () -> Void) {
        self.store = store
        self.whenInstalled = whenInstalled
    }

    /// - Parameter isAutomatic: false if Cadence may use the network only when asked.
    func begin(isAutomatic: Bool) {
        if isAutomatic { download(isAskedFor: false) } else { status = .offered }
    }

    /// The person asked for it, so any connection will do.
    func downloadNow() { download(isAskedFor: true) }

    /// What has arrived is kept for the next time.
    func stop() { work?.cancel() }

    private func download(isAskedFor: Bool) {
        let previous = work
        previous?.cancel()
        status = .downloading(0)
        work = Task {
            // Two downloads must never write to the same file.
            await previous?.value
            await keepTrying(ModelDownload(store: store, sparesMobileData: !isAskedFor))
        }
    }

    private func keepTrying(_ download: ModelDownload) async {
        while !Task.isCancelled {
            do {
                status = .downloading(0)
                try await download.run { progress in
                    Task { @MainActor [weak self] in self?.show(progress) }
                }
                status = .notNeeded
                return whenInstalled()
            } catch is URLError {
                guard !Task.isCancelled else { return }
                status = .waitingForConnection
                try? await Task.sleep(for: Self.timeBetweenAttempts, tolerance: .seconds(60))
            } catch {
                // Trying again by itself could fetch the same large file for ever.
                status = .failed(SetupModel.explain(error))
                return
            }
        }
    }

    private func show(_ progress: Double) {
        if case .downloading = status { status = .downloading(progress) }
    }
}
