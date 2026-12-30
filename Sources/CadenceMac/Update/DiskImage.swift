import Foundation
import os

/// Why an update did not work, for whoever looks into it. It stays on this Mac:
///
///     log show --last 1d --predicate 'subsystem == "io.github.koryei.cadence"'
let updateLog = Logger(subsystem: "io.github.koryei.cadence", category: "update")

/// Opens disk images without showing them to the person.
///
/// macOS 27 warns that `diskutil` will replace `hdiutil`. Change to it once every macOS
/// that Cadence supports offers the same there.
enum DiskImage {
    struct ToolFailure: Error, CustomStringConvertible {
        let tool: String
        let exitCode: Int32
        let message: String
        var description: String { "\(tool) ended with code \(exitCode): \(message)" }
    }

    static func open(_ image: URL, at folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try run(
            "/usr/bin/hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint",
            folder.path, image.path)
    }

    static func close(at folder: URL) {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        do {
            try run("/usr/bin/hdiutil", "detach", folder.path)
        } catch {
            // Something may still be reading it. Nothing can be lost, as it is read-only.
            try? run("/usr/bin/hdiutil", "detach", "-force", folder.path)
        }
    }

    /// Only the exit code decides whether it worked. A tool may also print warnings.
    static func run(_ path: String, _ arguments: String...) throws {
        // A file and not a pipe: a helper that the tool leaves running would keep a pipe
        // open, and Cadence would wait for it forever.
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("cadence-\(UUID().uuidString).log")
        try Data().write(to: output)
        defer { try? FileManager.default.removeItem(at: output) }
        let errors = try FileHandle(forWritingTo: output)
        defer { try? errors.close() }

        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: path)
        tool.arguments = arguments
        // Nobody is there to answer a question, such as a licence to agree to.
        tool.standardInput = FileHandle.nullDevice
        tool.standardOutput = FileHandle.nullDevice
        tool.standardError = errors
        try tool.run()
        tool.waitUntilExit()
        guard tool.terminationStatus != 0 else { return }
        let message = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        throw ToolFailure(
            tool: tool.executableURL?.lastPathComponent ?? path, exitCode: tool.terminationStatus,
            message: message.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
