import Foundation

/// A version number such as 1.0.2.
public struct AppVersion: Sendable, Equatable, Comparable, CustomStringConvertible {
    private let parts: [Int]

    /// Accepts exactly three plain numbers, so that one version can only be written
    /// one way: no "1.0", "1.0.02" or "1.0.2-beta".
    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
            .compactMap { $0.count <= 6 ? Int($0) : nil }
        guard parts.count == 3, parts.allSatisfy({ $0 >= 0 }) else { return nil }
        self.parts = parts
        guard description == text else { return nil }
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    public static func < (one: AppVersion, other: AppVersion) -> Bool {
        one.parts.lexicographicallyPrecedes(other.parts)
    }
}

/// What the published `latest.json` says about the newest version of Cadence.
///
/// Whoever controls the GitHub repository controls this, so it is only a hint about where
/// to look. The signature on the downloaded app decides whether it is ever installed.
struct UpdateManifest: Sendable, Equatable {
    /// The one place that knows where to ask: `updates/latest.json` on the main branch,
    /// changed by hand for each release. It is on GitHub, next to the downloads, so that
    /// updates keep working if the website's domain is ever lost.
    static let address = URL(
        string: "https://raw.githubusercontent.com/koryei/Cadence/refs/heads/main/updates/latest.json")!
    /// The real answer has about 200 bytes.
    static let largestSize = 10_000
    /// Version 1.0.2 has 2 MB. Anything far beyond that is not Cadence.
    static let largestImage = 40_000_000

    let version: AppVersion
    let image: URL
    let checksum: String

    init(_ data: Data) throws(UpdateFailure) {
        struct Answer: Decodable { var version, url, sha256: String }
        guard data.count <= Self.largestSize,
            let answer = try? JSONDecoder().decode(Answer.self, from: data),
            let version = AppVersion(answer.version),
            // Every release has exactly this address, so nothing else is accepted.
            answer.url == "https://github.com/koryei/Cadence/releases/download/"
                + "v\(version)/Cadence-\(version).dmg",
            let image = URL(string: answer.url),
            answer.sha256.utf8.count == 64,
            answer.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw .badAnswer }
        self.version = version
        self.image = image
        checksum = answer.sha256
    }
}
