import CadenceCore
import CryptoKit
import Foundation

/// The speech model on disk.
///
/// The download goes to a separate file that only gets the real name once its
/// checksum is right. So if the model exists, it is complete.
public struct ModelStore: Sendable {
    public enum Failure: Error { case damagedDownload }

    public let url: URL
    let model: SpeechModel

    public init(url: URL, model: SpeechModel = .standard) {
        self.url = url
        self.model = model
    }

    public var isInstalled: Bool { FileManager.default.fileExists(atPath: url.path) }

    var partial: URL { url.appendingPathExtension("partial") }

    /// How much free space the rest of the download and the prepared copy need, with some
    /// left over for everything else on this Mac.
    var spaceNeeded: Int {
        let attributes = try? FileManager.default.attributesOfItem(atPath: partial.path)
        let arrived = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        return max(0, model.size - arrived) + model.preparedSize + PreparedWeights.spaceToLeave
    }

    /// Opens the unfinished download to continue at its end.
    func openPartial() throws -> (file: FileHandle, size: Int) {
        try PrivateFiles.createDirectory(url.deletingLastPathComponent())
        if !FileManager.default.fileExists(atPath: partial.path) {
            try PrivateFiles.create(partial).close()
        }
        let file = try FileHandle(forUpdating: partial)
        return (file, Int(try file.seekToEnd()))
    }

    /// Checks the finished download and puts it in place.
    func install() throws {
        guard try Self.sha256(of: partial) == model.checksum else {
            // Continuing a damaged file could never succeed, so start afresh.
            try? FileManager.default.removeItem(at: partial)
            throw Failure.damagedDownload
        }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: partial, to: url)
        // It can be downloaded again, so it need not fill up the user's backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var installed = url
        try? installed.setResourceValues(values)
    }

    private static func sha256(of url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        // A piece at a time, so that the whole model is never in memory.
        while let data = try file.read(upToCount: 1 << 20), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
