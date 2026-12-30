import Foundation

public enum FileDigest {
    /// Uses the system's own tool, which saves a library that Linux lacks.
    public static func sha256(_ file: URL) throws -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        #if os(macOS)
            process.arguments = ["shasum", "-a", "256", file.path]
        #else
            process.arguments = ["sha256sum", file.path]
        #endif
        process.standardOutput = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0, let digest = text.split(separator: " ").first else {
            throw BenchError("cannot read \(file.lastPathComponent)")
        }
        return String(digest)
    }
}
