import CryptoKit
import Foundation
import Testing

@testable import CadenceMac

/// Uses the real addresses, but `FakeServer` answers instead of the internet.
@Suite(.serialized, .timeLimit(.minutes(1)))
struct UpdateDownloadTests {
    private let image = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 7 >> 2) })
    private let current = AppVersion("1.0.2")!
    private let site = UpdateManifest.address.host!
    private let folder: ScratchFolder

    init() throws { folder = try ScratchFolder() }

    private var download: UpdateDownload {
        UpdateDownload(configuration: {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [FakeServer.self]
            return configuration
        })
    }

    private func serve(_ content: Data, on host: String, change: (inout FakeServer.Site) -> Void = { _ in }) {
        var site = FakeServer.Site(content: content)
        change(&site)
        FakeServer.sites.withLock { $0[host] = site }
    }

    private func manifest(_ version: String, checksum: String? = nil) throws -> Data {
        let release = "https://github.com/koryei/Cadence/releases/download"
        let sum = SHA256.hash(data: image).map { String(format: "%02x", $0) }.joined()
        return try JSONEncoder().encode([
            "version": version, "url": "\(release)/v\(version)/Cadence-\(version).dmg",
            "sha256": checksum ?? sum,
        ])
    }

    @Test func findsAndSavesANewerVersion() async throws {
        serve(try manifest("1.0.3"), on: site)
        serve(image, on: "github.com")
        let newest = try #require(try await download.newest(after: current))
        #expect(newest.version == AppVersion("1.0.3"))
        try await download.save(newest, to: folder.file("new.dmg"))
        #expect(try Data(contentsOf: folder.file("new.dmg")) == image)
    }

    @Test(arguments: ["1.0.2", "1.0.1", "0.9.9"])
    func theSameOrAnOlderVersionIsNotOffered(version: String) async throws {
        serve(try manifest(version), on: site)
        #expect(try await download.newest(after: current) == nil)
    }

    @Test func theRequestSaysNothingAboutThePerson() async throws {
        serve(try manifest("1.0.2"), on: site)
        _ = try await download.newest(after: current)
        let requests = FakeServer.sites.withLock { [site] in $0[site]?.requests ?? [] }
        #expect(requests == [["User-Agent": "downloader", "Accept-Language": "en"]])
    }

    @Test func aFileWithAnotherChecksumIsRefused() async throws {
        serve(try manifest("1.0.3", checksum: String(repeating: "0", count: 64)), on: site)
        serve(image, on: "github.com")
        let newest = try #require(try await download.newest(after: current))
        await #expect(throws: UpdateFailure.wrongFile) {
            try await download.save(newest, to: folder.file("new.dmg"))
        }
        #expect(!FileManager.default.fileExists(atPath: folder.file("new.dmg").path))
    }

    @Test func aHugeFileIsRefused() async throws {
        serve(try manifest("1.0.3"), on: site)
        serve(Data(count: UpdateManifest.largestImage + 1), on: "github.com")
        let newest = try #require(try await download.newest(after: current))
        await #expect(throws: UpdateFailure.wrongFile) {
            try await download.save(newest, to: folder.file("new.dmg"))
        }
    }

    /// GitHub sends a release download on to another host, which has to be allowed.
    @Test(arguments: [
        ("https://release-assets.githubusercontent.com/file?signature=1", true),
        ("http://release-assets.githubusercontent.com/file", false),
        ("file:///tmp/Cadence.dmg", false),
    ])
    func redirectsAreFollowedOnlyWhenEncrypted(address: String, isFollowed: Bool) async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let url = try #require(URL(string: "https://github.com/koryei/Cadence"))
        let response = try #require(
            HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: nil))
        let next = URLRequest(url: try #require(URL(string: address)))
        let followed = await withCheckedContinuation { answer in
            SecureRedirects().urlSession(
                session, task: session.dataTask(with: url), willPerformHTTPRedirection: response,
                newRequest: next
            ) { answer.resume(returning: $0) }
        }
        #expect((followed?.url == next.url) == isFollowed)
    }

    @Test func problemsAreToldApart() async throws {
        serve(Data(), on: site) { $0.status = 503 }
        await #expect(throws: UpdateFailure.badAnswer) { try await download.newest(after: current) }
        serve(Data(repeating: 32, count: 100), on: site) { $0.breaksAfter = 10 }
        await #expect(throws: UpdateFailure.offline) { try await download.newest(after: current) }
    }
}
