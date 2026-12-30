import Foundation

/// One test recording, as listed in `bench/clips/manifest.json`.
public struct Clip: Codable, Sendable {
    public let id: String
    public let speaker: String
    /// The length this clip was picked for, used to group results.
    public let targetSeconds: Double
    public let durationSeconds: Double
    public let transcript: String
    public let wavSHA256: String

    enum CodingKeys: String, CodingKey {
        case id, speaker, transcript
        case targetSeconds = "target_seconds"
        case durationSeconds = "duration_seconds"
        case wavSHA256 = "wav_sha256"
    }
}

public struct ClipManifest: Codable, Sendable {
    public let clips: [Clip]

    public static func load(from url: URL) throws -> [Clip] {
        try JSONDecoder().decode(ClipManifest.self, from: Data(contentsOf: url)).clips
    }
}
