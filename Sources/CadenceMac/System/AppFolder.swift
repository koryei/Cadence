import CadenceCore
import Darwin
import Foundation

/// Cadence's private folder in Application Support.
public struct AppFolder: Sendable {
    public enum Failure: Error { case alreadyInUse }

    public let url: URL
    public var history: URL { url.appendingPathComponent("History") }
    public var model: URL { url.appendingPathComponent("Models/ggml-base.en.bin") }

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
            throw Failure.alreadyInUse
        }
        // Left open on purpose: macOS releases the lock when Cadence exits, even
        // after a crash.
    }
}
