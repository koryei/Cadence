import Foundation

/// How Cadence asks for a file without saying anything about the person or the app.
///
/// Cadence uses the network for two things only: `ModelDownload`, once, and
/// `UpdateDownload`. Neither runs by itself if the person switched updates off. Both go through here.
enum PrivateRequest {
    static func make(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 30)
        // By default macOS would add the app's name, the system version and the
        // user's languages.
        request.setValue("downloader", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }

    /// Keeps nothing between requests: no cookies, no cache and no passwords.
    static func session(
        _ configuration: URLSessionConfiguration, delegate: (any URLSessionDelegate)? = nil
    ) -> URLSession {
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }
}
