import Foundation

/// A stand-in for the app's history: one line of text per dictation, pushed
/// out to the drive before the text is inserted, so no words are lost.
public final class HistoryFile {
    private let handle: FileHandle

    public init(at url: URL) throws {
        try Data().write(to: url)
        handle = try FileHandle(forWritingTo: url)
    }

    public func save(_ text: String) throws {
        try handle.write(contentsOf: Data((text + "\n").utf8))
        try handle.synchronize()
    }
}
