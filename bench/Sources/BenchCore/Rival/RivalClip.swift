import Foundation

/// One recording in a rival manifest: the sound to play and the words it says.
///
/// The manifest is a small JSON file in the folder given to `--clips`, next to
/// the sound files:
///
///     { "clips": [
///         { "id": "call-01", "file": "call-01.wav",
///           "reference": "Please call me tomorrow.", "seconds": 2.4 }
///     ] }
public struct RivalClip: Codable, Sendable, Equatable {
    public let id: String
    /// What a person should have got. Capitals and punctuation count.
    public let reference: String
    /// The sound, relative to the clips folder.
    public let file: String
    /// How long the sound lasts. Only used to say ahead of time how long a run
    /// will take, so it is optional.
    public let seconds: Double?

    public init(id: String, reference: String, file: String, seconds: Double? = nil) {
        self.id = id
        self.reference = reference
        self.file = file
        self.seconds = seconds
    }
}

public struct RivalManifest: Codable, Sendable, Equatable {
    public let clips: [RivalClip]

    public init(clips: [RivalClip]) { self.clips = clips }

    public static func load(from url: URL) throws -> [RivalClip] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw BenchError("there is no clip manifest at \(url.path)")
        }
        let manifest: RivalManifest
        do {
            manifest = try JSONDecoder().decode(RivalManifest.self, from: Data(contentsOf: url))
        } catch let error as BenchError {
            throw error
        } catch {
            throw BenchError("\(url.lastPathComponent) is not a clip manifest: \(error)")
        }
        return try checked(manifest.clips)
    }

    /// Refuses clips that could not be scored. A run with them would produce a
    /// number that means nothing, which is worse than no number.
    public static func checked(_ clips: [RivalClip]) throws -> [RivalClip] {
        guard !clips.isEmpty else {
            throw BenchError("the manifest lists no clips, so there is nothing to measure")
        }
        var seen = Set<String>()
        for clip in clips {
            guard !clip.id.isEmpty else { throw BenchError("a clip in the manifest has no id") }
            guard seen.insert(clip.id).inserted else { throw BenchError("two clips are called \(clip.id)") }
            guard !clip.file.isEmpty else { throw BenchError("clip \(clip.id) has no sound file") }
            guard !clip.reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw BenchError("clip \(clip.id) has no reference text, so its accuracy cannot be scored")
            }
            if let seconds = clip.seconds, seconds <= 0 {
                throw BenchError("clip \(clip.id) says it lasts \(seconds) seconds")
            }
        }
        return clips
    }

    /// Where the sound is. A file name may also be a full path.
    public static func file(for clip: RivalClip, in folder: URL) -> URL {
        clip.file.hasPrefix("/") ? URL(fileURLWithPath: clip.file) : folder.appendingPathComponent(clip.file)
    }
}
