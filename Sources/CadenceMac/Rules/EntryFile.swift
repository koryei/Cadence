import CadenceCore
import Foundation

/// A list the person typed in, such as their dictionary, in one private file.
///
/// They cannot easily recreate it, so damage never leads to silent deletion.
/// Whatever can be read is kept in use, and the damaged file is set aside under
/// another name for as long as the user wants it.
struct EntryFile<Element: Codable> {
    struct Loaded {
        var elements: [Element]
        /// Where the damaged original is now, if there was damage.
        var damagedCopy: URL?
    }

    let url: URL

    /// - Parameter check: throws if the entries cannot be used together.
    /// - Throws: only if the file exists but cannot be opened or set aside. It
    ///   must then not be overwritten, since its contents are unknown.
    func load(check: ([Element]) throws -> Void) throws -> Loaded {
        guard FileManager.default.fileExists(atPath: url.path) else { return Loaded(elements: []) }
        let data = try Data(contentsOf: url)
        if let elements = try? JSONDecoder().decode([Element].self, from: data),
            (try? check(elements)) != nil
        {
            return Loaded(elements: elements)
        }

        let readable = (try? JSONDecoder().decode([Attempt].self, from: data)) ?? []
        var kept: [Element] = []
        for element in readable.compactMap(\.element) where (try? check(kept + [element])) != nil {
            kept.append(element)
        }
        let damagedCopy = try setAside()
        try save(kept)
        return Loaded(elements: kept, damagedCopy: damagedCopy)
    }

    func save(_ elements: [Element]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try PrivateFiles.writeAtomically(encoder.encode(elements), to: url)
    }

    /// Renames the file without replacing an earlier damaged copy.
    private func setAside() throws -> URL {
        let name = url.deletingPathExtension().lastPathComponent
        let folder = url.deletingLastPathComponent()
        var number = 1
        while true {
            let candidate = folder.appendingPathComponent("\(name) (damaged \(number)).json")
            if !FileManager.default.fileExists(atPath: candidate.path) {
                try FileManager.default.moveItem(at: url, to: candidate)
                return candidate
            }
            number += 1
        }
    }

    /// Decodes one element without letting its problems affect the others.
    private struct Attempt: Decodable {
        let element: Element?
        init(from decoder: any Decoder) throws { element = try? Element(from: decoder) }
    }
}
