import Foundation

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// File helpers for private content: only the user can read these files, and a
/// replaced file is always either the complete old one or the complete new one.
package enum PrivateFiles {
    package static func createDirectory(_ url: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        // Also corrects a folder that already existed with looser permissions.
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    /// Creates an empty file and opens it. Refuses to replace an existing one.
    package static func create(_ url: URL) throws -> FileHandle {
        let descriptor = open(url.path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw currentError() }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    package static func writeAtomically(_ data: Data, to url: URL) throws {
        let temporary = url.appendingPathExtension("tmp")
        try? FileManager.default.removeItem(at: temporary)
        do {
            let handle = try create(temporary)
            defer { try? handle.close() }
            try handle.write(contentsOf: data)
            try flush(handle)
            guard rename(temporary.path, url.path) == 0 else { throw currentError() }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        flushDirectory(url.deletingLastPathComponent())
    }

    /// Makes sure the contents reach the disk before anything written or deleted
    /// afterwards. Without this, a power cut could keep the deletion of a
    /// recording but lose the transcript that replaced it.
    package static func flush(_ handle: FileHandle) throws {
        #if canImport(Darwin)
            // On a Mac this keeps the order without the much slower full flush.
            if fcntl(handle.fileDescriptor, F_BARRIERFSYNC) == 0 { return }
        #endif
        try handle.synchronize()
    }

    /// The new name is stored in the folder, so the folder is flushed as well.
    private static func flushDirectory(_ url: URL) {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        try? flush(FileHandle(fileDescriptor: descriptor, closeOnDealloc: true))
    }

    private static func currentError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
