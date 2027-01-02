import Foundation

/// A clip of the accuracy set, as listed in `bench/clips/accuracy.json`.
public struct AccuracyClip: Codable, Sendable {
    /// Ideas may be tried out on `tune`. Only `heldOut` counts as a result.
    public enum Split: String, Codable, Sendable {
        case tune
        case heldOut = "held-out"
    }

    public let id: String
    public let speaker: String
    public let split: Split
    public let durationSeconds: Double
    public let transcript: String

    enum CodingKeys: String, CodingKey {
        case id, speaker, split, transcript
        case durationSeconds = "duration_seconds"
    }

    public static func load(from url: URL) throws -> [AccuracyClip] {
        struct Manifest: Decodable { let clips: [AccuracyClip] }
        return try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url)).clips
    }
}

/// The accuracy set and the versions made from it. Each is a folder of its own.
public enum AccuracySet: String, Codable, Sendable, CaseIterable {
    case clean
    /// Two clips of one speaker with a pause between them, listed in `paused.json`.
    case paused
    /// With cafeteria noise, 10 or 5 dB below the speech.
    case noise10, noise5
    /// With the last word lowered by 12 or 20 dB.
    case quiet12, quiet20
}

extension Array {
    /// Evenly spread picks, so that a short sample still covers every speaker.
    public func spread(_ count: Int) -> [Element] {
        guard count < self.count else { return self }
        return (0..<Swift.max(count, 0)).map { self[$0 * self.count / count] }
    }
}
