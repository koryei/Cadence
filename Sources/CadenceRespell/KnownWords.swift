import Foundation

/// Every English word and real name we know of, to tell them from misheard ones.
///
/// The file stays on disk and only the pages that are looked at are read, so its
/// 2.5 MB are not held in memory.
public struct KnownWords: Sendable {
    private let lines: Data

    /// - Parameter url: one lowercase word on each line, sorted by bytes.
    public init(contentsOf url: URL) throws {
        lines = try Data(contentsOf: url, options: .alwaysMapped)
    }

    /// Ignores case and a plural or possessive "s".
    func contains(_ word: String) -> Bool {
        var word = word.lowercased()
        // Only accents can be written in two ways, and most words have none.
        if !word.utf8.allSatisfy({ $0 < 128 }) { word = word.precomposedStringWithCanonicalMapping }
        return isListed(word) || (word.hasSuffix("s") && isListed(String(word.dropLast())))
    }

    private func isListed(_ word: String) -> Bool {
        let wanted = Array(word.utf8)
        let newline = UInt8(ascii: "\n")
        return lines.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var low = 0
            var high = bytes.count
            while low < high {
                // Back from the middle to where that line begins.
                var start = (low + high) / 2
                while start > low, bytes[start - 1] != newline { start -= 1 }
                var end = start
                while end < bytes.count, bytes[end] != newline { end += 1 }
                let line = bytes[start..<end]
                if line.elementsEqual(wanted) { return true }
                if line.lexicographicallyPrecedes(wanted) { low = end + 1 } else { high = start }
            }
            return false
        }
    }
}
