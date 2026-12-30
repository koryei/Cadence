import CadenceCore
import CryptoKit
import Foundation

/// The speech model on disk.
///
/// The download goes to a separate file that only gets the real name once its
/// checksum is right. So if the model exists, it is complete.
public struct ModelStore: Sendable {
    public enum Failure: Error { case damagedDownload }

    /// OpenAI's English "base" model, converted by the whisper.cpp project.
    static let checksum = "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002"

    public let url: URL
    let checksum: String

    public init(url: URL) { self.init(url: url, checksum: Self.checksum) }

    init(url: URL, checksum: String) {
        self.url = url
        self.checksum = checksum
    }

    public var isInstalled: Bool { FileManager.default.fileExists(atPath: url.path) }

    var partial: URL { url.appendingPathExtension("partial") }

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
        guard try Self.sha256(of: partial) == checksum else {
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
