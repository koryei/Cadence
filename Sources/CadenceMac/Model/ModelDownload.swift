import Foundation

/// Downloads the speech model during setup.
///
/// This file holds the only networking code in Cadence. It runs when the user
/// asks for the model, and never again once the model is there.
public struct ModelDownload: Sendable {
    public enum Failure: Error, Equatable {
        case unexpectedAnswer(status: Int)
        case tooLarge
    }

    static let address = URL(
        string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin")!
    /// The model is 148 MB. Anything far beyond that is not the model.
    private static let largestSize = 200_000_000

    private let store: ModelStore
    private let source: URL
    private let configuration: @Sendable () -> URLSessionConfiguration

    public init(store: ModelStore) {
        self.init(store: store, source: Self.address, configuration: { .ephemeral })
    }

    init(
        store: ModelStore, source: URL,
        configuration: @escaping @Sendable () -> URLSessionConfiguration
    ) {
        self.store = store
        self.source = source
        self.configuration = configuration
    }

    /// Downloads, checks and installs the model. Cancelling the task keeps what
    /// has arrived, and the next call continues from there.
    /// - Parameter progress: from 0 to 1.
    public func run(progress: @escaping @Sendable (Double) -> Void) async throws {
        guard !store.isInstalled else { return }
        var (file, size) = try store.openPartial()
        defer { try? file.close() }
        do {
            try await fetch(into: file, from: size, progress: progress)
        } catch Failure.unexpectedAnswer(status: 416) {
            // "Nothing after that point": the file is complete already, or not
            // what we think it is. The checksum tells which.
            if (try? store.install()) != nil { return }
            (file, size) = try store.openPartial()
            try await fetch(into: file, from: size, progress: progress)
        }
        try Task.checkCancellation()
        try store.install()
    }

    private func fetch(
        into file: FileHandle, from start: Int, progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        var request = URLRequest(url: source, timeoutInterval: 30)
        if start > 0 { request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range") }
        // By default macOS would add the app's name, the system version and the
        // user's languages.
        request.setValue("downloader", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        // A compressed answer would not match the position we continue from.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

        let settings = configuration()
        settings.httpCookieStorage = nil
        settings.urlCache = nil
        settings.urlCredentialStorage = nil
        let receiver = Receiver(
            file: file, start: start, largestSize: Self.largestSize, progress: progress)
        let session = URLSession(configuration: settings, delegate: receiver, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                receiver.finished = continuation
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }
}

/// Writes the data to disk as it arrives.
///
/// `@unchecked Sendable`: set up before the transfer starts, and from then on
/// used only by the session, which calls one method at a time.
private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    var finished: CheckedContinuation<Void, any Error>?
    private let file: FileHandle
    private let largestSize: Int
    private let progress: @Sendable (Double) -> Void
    private var received: Int
    private var total = 0
    private var shownPercent = -1
    private var failure: (any Error)?

    init(
        file: FileHandle, start: Int, largestSize: Int,
        progress: @escaping @Sendable (Double) -> Void
    ) {
        self.file = file
        self.received = start
        self.largestSize = largestSize
        self.progress = progress
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let response = response as? HTTPURLResponse
        do {
            switch response?.statusCode ?? 0 {
            case 206 where continuesHere(response): break
            case 200:
                // The server ignored our position and starts at the beginning.
                received = 0
                try file.truncate(atOffset: 0)
            case let status: throw ModelDownload.Failure.unexpectedAnswer(status: status)
            }
            total = received + Int(max(0, response?.expectedContentLength ?? 0))
            guard total <= largestSize else { throw ModelDownload.Failure.tooLarge }
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        do {
            guard received + data.count <= largestSize else { throw ModelDownload.Failure.tooLarge }
            try file.write(contentsOf: data)
            received += data.count
            reportProgress()
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
    ) {
        if let problem = failure ?? error {
            finished?.resume(throwing: problem)
        } else {
            finished?.resume()
        }
        finished = nil
    }

    private func continuesHere(_ response: HTTPURLResponse?) -> Bool {
        response?.value(forHTTPHeaderField: "Content-Range")?.hasPrefix("bytes \(received)-") == true
    }

    /// Once per percent, instead of thousands of times.
    private func reportProgress() {
        guard total > 0 else { return }
        let percent = received * 100 / total
        guard percent != shownPercent else { return }
        shownPercent = percent
        progress(Double(received) / Double(total))
    }
}
