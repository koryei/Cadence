import Foundation
import Security
import os

/// Who made an app, according to its signature.
///
/// This is what protects people if someone takes over the site or the downloads: an
/// app made by anybody else cannot carry our signature, so it is never installed. It
/// is also the rule by which macOS decides whether an app keeps its permissions.
struct AppIdentity: Sendable, Equatable {
    /// macOS's own rule for "a later version of this same app". It names the bundle
    /// identifier and the certificate.
    let requirement: String
    /// The certificate itself. Compared as well, so that a rule which turned out to
    /// be too generous would still not let a stranger in.
    let certificate: Data

    /// The identity of the program that is running right now.
    /// - Returns: nil for a build without a certificate, which must never update.
    static func ofRunningApp() -> AppIdentity? {
        var running: SecCode?
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
            // Fails if the app on disk is no longer the one that is running.
            SecCodeCheckValidity(running, [], nil) == errSecSuccess
        else { return nil }
        var app: SecStaticCode?
        guard SecCodeCopyStaticCode(running, [], &app) == errSecSuccess, let app else { return nil }
        return AppIdentity(app)
    }

    init?(app url: URL) {
        guard let app = Self.open(url) else { return nil }
        self.init(app)
    }

    private init?(_ app: SecStaticCode) {
        var rule: SecRequirement?
        var text: CFString?
        guard let certificate = Self.details(of: app).certificate,
            SecCodeCopyDesignatedRequirement(app, [], &rule) == errSecSuccess, let rule,
            SecRequirementCopyString(rule, [], &text) == errSecSuccess, let text
        else { return nil }
        requirement = text as String
        self.certificate = certificate
    }

    /// Checks every file of an app, and that the same maker signed it.
    /// - Returns: what the app says about itself, which the signature covers too.
    func check(_ url: URL) throws(UpdateFailure) -> [String: Any] {
        var rule: SecRequirement?
        guard let app = Self.open(url),
            SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess,
            let rule
        else { throw .wrongSignature }
        // The strictest check there is, including the speech engine inside the app.
        // It never asks a server about the certificate.
        let everything = SecCSFlags(
            rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSCheckAllArchitectures
                | kSecCSRestrictSymlinks)
        let result = SecStaticCodeCheckValidity(app, [everything, .noNetworkAccess], rule)
        guard result == errSecSuccess else {
            updateLog.error("The signature was refused with code \(result)")
            throw .wrongSignature
        }
        let details = Self.details(of: app)
        guard details.certificate == certificate else { throw .wrongSignature }
        return details.info
    }

    private static func open(_ url: URL) -> SecStaticCode? {
        var app: SecStaticCode?
        let result = SecStaticCodeCreateWithPath(url as CFURL, [], &app)
        return result == errSecSuccess ? app : nil
    }

    private static func details(of app: SecStaticCode) -> (certificate: Data?, info: [String: Any]) {
        var found: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(app, flags, &found) == errSecSuccess,
            let found = found as? [String: Any]
        else { return (nil, [:]) }
        // The first one is the maker's. An ad-hoc signature has none.
        let certificates = found[kSecCodeInfoCertificates as String] as? [SecCertificate]
        return (
            certificates?.first.map { SecCertificateCopyData($0) as Data },
            found[kSecCodeInfoPList as String] as? [String: Any] ?? [:]
        )
    }
}
