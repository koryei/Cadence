import CadenceCore
import Darwin
import Foundation

/// Cadence's private folder in Application Support.
public struct AppFolder: Sendable {
    public enum Failure: Error { case alreadyInUse }

    public let url: URL
    public var history: URL { url.appendingPathComponent("History") }
    /// Where an update is unpacked. Empty except for a few seconds.
    public var update: URL { url.appendingPathComponent("Update") }
    public var model: URL { models.appendingPathComponent(SpeechModel.standard.fileName) }
    /// The model of older versions, if it was ever downloaded.
    public var formerModel: URL { models.appendingPathComponent(SpeechModel.formerFileName) }
    private var models: URL { url.appendingPathComponent("Models") }

    public init(url: URL = .applicationSupportDirectory.appendingPathComponent("Cadence")) throws {
        self.url = url
        try PrivateFiles.createDirectory(url)
    }

    /// Makes sure only one copy of Cadence uses the folder until it exits. A
    /// second copy would mistake a recording in progress for one left by a crash.
    public func claim() throws {
        let lock = url.appendingPathComponent("in-use").path
        let descriptor = open(lock, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0, flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if descriptor >= 0 { close(descriptor) }
            throw Failure.alreadyInUse
        }
        // Left open on purpose: macOS releases the lock when Cadence exits, even
        // after a crash.
    }

    /// The same, for a new version that starts while the old one is still closing.
    public func claim(waitingUpTo limit: Duration) async throws {
        let deadline = ContinuousClock.now + limit
        while true {
            do {
                return try claim()
            } catch Failure.alreadyInUse where ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(200))
            }
        }
    }
}
