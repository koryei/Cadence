import CryptoKit
import Foundation
import os

/// Asks GitHub for the newest version and downloads it.
struct UpdateDownload: Sendable {
    var configuration: @Sendable () -> URLSessionConfiguration = { .ephemeral }
    /// Waits for a connection instead of giving up at once. For automatic checks,
    /// which often run just after the Mac wakes up, before Wi-Fi is back.
    var waitsForConnection = false

    /// The newest version, or nil if it is not newer than the given one.
    func newest(after current: AppVersion) async throws -> UpdateManifest? {
        let answer = try await fetch(UpdateManifest.address, upTo: UpdateManifest.largestSize) {
            .badAnswer
        }
        let manifest = try UpdateManifest(answer)
        return manifest.version > current ? manifest : nil
    }

    /// Saves the disk image, but only if it is exactly the published file.
    func save(_ manifest: UpdateManifest, to file: URL) async throws {
        let image = try await fetch(manifest.image, upTo: UpdateManifest.largestImage) { .wrongFile }
        let checksum = SHA256.hash(data: image).map { String(format: "%02x", $0) }.joined()
        guard checksum == manifest.checksum else { throw UpdateFailure.wrongFile }
        try image.write(to: file, options: .withoutOverwriting)
    }

    private func fetch(
        _ url: URL, upTo limit: Int, tooLarge: () -> UpdateFailure
    ) async throws -> Data {
        let settings = configuration()
        settings.waitsForConnectivity = waitsForConnection
        settings.timeoutIntervalForResource = 600
        let session = PrivateRequest.session(settings)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(
                for: PrivateRequest.make(url), delegate: SecureRedirects())
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateFailure.badAnswer
            }
            guard response.expectedContentLength <= limit else { throw tooLarge() }
            var data = Data()
            // The announced size may be missing or wrong, so count as well.
            for try await byte in bytes {
                guard data.count < limit else { throw tooLarge() }
                data.append(byte)
            }
            return data
        } catch let error as URLError where error.code != .cancelled {
            updateLog.error("The connection failed with code \(error.code.rawValue)")
            throw UpdateFailure.offline
        }
    }
}

/// Follows redirects, also to another host, but never to an unencrypted address. GitHub
/// sends every download of a release file on to a second host.
final class SecureRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(request.url?.scheme == "https" ? request : nil)
    }
}
