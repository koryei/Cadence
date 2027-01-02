import CadenceCore
import CryptoKit
import Foundation
import Synchronization
import Testing

@testable import CadenceMac

/// Plays the part of the download server. Every test uses its own host name.
final class FakeServer: URLProtocol, @unchecked Sendable {
    struct Site: Sendable {
        var content: Data
        var supportsResume = true
        /// The connection breaks after this many bytes.
        var breaksAfter: Int?
        var status: Int?
        var requests: [[String: String]] = []
    }
    static let sites = Mutex<[String: Site]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host else { return }
        let site = Self.sites.withLock { sites in
            sites[host]?.requests.append(request.allHTTPHeaderFields ?? [:])
            return sites[host]!
        }
        let range = request.value(forHTTPHeaderField: "Range")
        let asked = range.flatMap { Int($0.dropFirst("bytes=".count).dropLast()) } ?? 0
        let start = site.supportsResume ? asked : 0
        let isPastEnd = start >= site.content.count
        let body = isPastEnd ? Data() : site.content[start...]
        let status = site.status ?? (isPastEnd ? 416 : start > 0 ? 206 : 200)
        var headers = ["Content-Length": "\(body.count)"]
        if status == 206 {
            headers["Content-Range"] = "bytes \(start)-\(site.content.count - 1)/\(site.content.count)"
        }
        let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let limit = site.breaksAfter {
            client?.urlProtocol(self, didLoad: body.prefix(limit))
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        } else {
            client?.urlProtocol(self, didLoad: Data(body))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
struct ModelDownloadTests {
    private let model = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })
    private let host = "\(UUID().uuidString.lowercased()).test"
    private let folder: ScratchFolder
    private let store: ModelStore

    init() throws {
        folder = try ScratchFolder()
        let checksum = SHA256.hash(data: model).map { String(format: "%02x", $0) }.joined()
        store = ModelStore(
            url: folder.file("Models/model.bin"),
            model: SpeechModel(
                fileName: "model.bin", address: URL(string: "https://\(host)/model.bin")!,
                checksum: checksum, size: model.count, preparedSize: 400_000))
    }

    private func serve(_ change: (inout FakeServer.Site) -> Void = { _ in }) {
        var site = FakeServer.Site(content: model)
        change(&site)
        FakeServer.sites.withLock { $0[host] = site }
    }

    private func download(free: Int = .max) async throws {
        let download = ModelDownload(
            store: store,
            configuration: {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.protocolClasses = [FakeServer.self]
                return configuration
            }, freeSpace: { _ in free })
        try await download.run { _ in }
    }

    private var requests: [[String: String]] {
        FakeServer.sites.withLock { $0[host]?.requests ?? [] }
    }

    private func startPartial(_ data: Data) throws {
        let (file, _) = try store.openPartial()
        try file.write(contentsOf: data)
        try file.close()
    }

    @Test func downloadsOnceAndThenNeverAgain() async throws {
        serve()
        try await download()
        #expect(try Data(contentsOf: store.url) == model)
        #expect(!FileManager.default.fileExists(atPath: store.partial.path))
        try await download()
        #expect(requests.count == 1)
        #expect(requests[0]["User-Agent"] == "downloader")
    }

    @Test func continuesAfterALostConnection() async throws {
        try startPartial(model.prefix(100_000))
        serve()
        try await download()
        #expect(requests[0]["Range"] == "bytes=100000-")
        #expect(try Data(contentsOf: store.url) == model)
    }

    @Test func aBrokenDownloadIsNotMistakenForTheModel() async throws {
        serve { $0.breaksAfter = 50_000 }
        await #expect(throws: (any Error).self) { try await download() }
        #expect(!store.isInstalled)
        serve()
        try await download()
        #expect(try Data(contentsOf: store.url) == model)
    }

    @Test func startsOverIfTheServerCannotContinue() async throws {
        try startPartial(model.prefix(100_000))
        serve { $0.supportsResume = false }
        try await download()
        #expect(try Data(contentsOf: store.url) == model)
    }

    /// Cadence closed after the last byte but before the check.
    @Test func finishesADownloadThatOnlyLackedTheCheck() async throws {
        try startPartial(model)
        serve()
        try await download()
        #expect(store.isInstalled)
    }

    @Test func refusesTheWrongContent() async throws {
        try startPartial(Data(repeating: 0, count: 1_000))
        serve()
        await #expect(throws: ModelStore.Failure.damagedDownload) { try await download() }
        #expect(!store.isInstalled)
        // The damage is gone, so trying again works.
        try await download()
        #expect(store.isInstalled)
    }

    /// The prepared copy needs room as well, and what has arrived needs no more.
    @Test func aFullDiskIsNoticedBeforeDownloading() async throws {
        try startPartial(model.prefix(100_000))
        serve()
        let needed = 200_000 + 400_000 + PreparedWeights.spaceToLeave
        await #expect(throws: ModelDownload.Failure.notEnoughSpace(needed: needed)) {
            try await download(free: needed - 1)
        }
        #expect(requests.isEmpty)
        try await download(free: needed)
        #expect(store.isInstalled)
    }

    @Test func anErrorPageIsNotSaved() async throws {
        serve { $0.status = 503 }
        await #expect(throws: ModelDownload.Failure.unexpectedAnswer(status: 503)) {
            try await download()
        }
        #expect(try Data(contentsOf: store.partial).isEmpty)
    }
}
