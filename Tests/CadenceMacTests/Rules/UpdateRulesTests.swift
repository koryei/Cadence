import Foundation
import Testing

@testable import CadenceMac

struct UpdateRulesTests {
    @Test(arguments: [("1.0.2", "1.0.3"), ("1.9.9", "1.10.0"), ("1.99.99", "2.0.0"), ("0.0.9", "0.0.10")])
    func newerVersionsAreRecognised(older: String, newer: String) throws {
        let (older, newer) = (try #require(AppVersion(older)), try #require(AppVersion(newer)))
        #expect(older < newer)
        #expect(!(newer < older))
        #expect(!(newer < newer))
    }

    @Test(arguments: [
        "", "1", "1.0", "1.0.2.3", "1.0.x", "1.0.2-beta", "1.0.02", "+1.0.2", "-1.0.2", " 1.0.2",
        "1..2", "1.0.9999999", "1.0.٣",
    ])
    func unusualVersionsAreRefused(text: String) {
        #expect(AppVersion(text) == nil)
    }

    private static let release = "https://github.com/koryei/Cadence/releases/download"
    private static let checksum = String(repeating: "0a", count: 32)

    private func manifest(
        version: String = "1.2.3", url: String = "\(release)/v1.2.3/Cadence-1.2.3.dmg",
        sha256: String = checksum
    ) throws -> UpdateManifest {
        try UpdateManifest(
            JSONEncoder().encode(["version": version, "url": url, "sha256": sha256]))
    }

    /// The exact text that `scripts/stamp_site.sh` writes.
    @Test func thePublishedFormatIsUnderstood() throws {
        let text = """
            { "version": "1.0.2", "url": "\(Self.release)/v1.0.2/Cadence-1.0.2.dmg", "sha256": "\(Self.checksum)" }

            """
        let manifest = try UpdateManifest(Data(text.utf8))
        #expect(manifest.version == AppVersion("1.0.2"))
        #expect(manifest.image.absoluteString == "\(Self.release)/v1.0.2/Cadence-1.0.2.dmg")
        #expect(manifest.checksum == Self.checksum)
    }

    /// The file installed apps read from the main branch. A slip made by editing it
    /// would otherwise only show as an error on people's Macs.
    @Test func theCommittedManifestIsUnderstood() throws {
        var file = URL(fileURLWithPath: #filePath)
        // Up from Tests/CadenceMacTests/Rules to the top of the repository.
        for _ in 1...4 { file.deleteLastPathComponent() }
        file.appendPathComponent("updates/latest.json")
        _ = try UpdateManifest(Data(contentsOf: file))
    }

    @Test(arguments: [
        "http://github.com/koryei/Cadence/releases/download/v1.2.3/Cadence-1.2.3.dmg",
        "https://github.com.example.com/koryei/Cadence/releases/download/v1.2.3/Cadence-1.2.3.dmg",
        "https://github.com@example.com/koryei/Cadence/releases/download/v1.2.3/Cadence-1.2.3.dmg",
        "https://github.com/someone/Cadence/releases/download/v1.2.3/Cadence-1.2.3.dmg",
        "https://github.com/koryei/Cadence/releases/download/../../../../someone/x/Cadence-1.2.3.dmg",
        // The file of another version than the one it claims to be.
        "https://github.com/koryei/Cadence/releases/download/v1.0.0/Cadence-1.0.0.dmg",
        "file:///tmp/Cadence-1.2.3.dmg",
    ])
    func onlyOurOwnReleasesAreAccepted(url: String) {
        #expect(throws: UpdateFailure.badAnswer) { try manifest(url: url) }
    }

    @Test func damagedAnswersAreRefused() {
        #expect(throws: UpdateFailure.badAnswer) { try manifest(version: "latest") }
        #expect(throws: UpdateFailure.badAnswer) { try manifest(sha256: "") }
        #expect(throws: UpdateFailure.badAnswer) {
            try manifest(sha256: String(repeating: "zz", count: 32))
        }
        #expect(throws: UpdateFailure.badAnswer) { try UpdateManifest(Data("<html>".utf8)) }
        let padding = Data(repeating: 32, count: UpdateManifest.largestSize)
        #expect(throws: UpdateFailure.badAnswer) { try UpdateManifest(padding) }
    }

    @Test func restartsOnlyWhenNobodyWouldNotice() throws {
        let quiet = RestartRules.Activity(
            isDictating: false, isTranscribing: false, hasOpenWindow: false, secondsLeftAlone: 300)
        #expect(RestartRules.wait(for: quiet) == nil)
        // Any one of these is reason enough to wait, however long the Mac was left alone.
        for reason in [
            \RestartRules.Activity.isDictating, \.isTranscribing, \.hasOpenWindow,
        ] {
            var busy = quiet
            busy.secondsLeftAlone = 90_000
            busy[keyPath: reason] = true
            #expect(try #require(RestartRules.wait(for: busy)) >= 60)
        }
    }

    @Test func looksAgainWhenTheQuietTimeCouldBeOver() {
        var activity = RestartRules.Activity(
            isDictating: false, isTranscribing: false, hasOpenWindow: false, secondsLeftAlone: 0)
        #expect(RestartRules.wait(for: activity) == 300)
        activity.secondsLeftAlone = 200
        #expect(RestartRules.wait(for: activity) == 100)
        // Never in quick succession, which would keep the Mac awake.
        activity.secondsLeftAlone = 299.9
        #expect(RestartRules.wait(for: activity) == 30)
    }

    /// Someone who pressed the button should not be told to close their windows:
    /// the app closes them itself. Only a dictation still in progress waits.
    @Test func anAskedForUpdateWaitsForDictationOnly() {
        let open = RestartRules.Activity(
            isDictating: false, isTranscribing: false, hasOpenWindow: true, secondsLeftAlone: 0)
        #expect(RestartRules.canInstallNow(open))
        for reason in [\RestartRules.Activity.isDictating, \.isTranscribing] {
            var busy = open
            busy[keyPath: reason] = true
            #expect(!RestartRules.canInstallNow(busy))
        }
    }

    @Test func explainsWhyACopyCannotUpdate() {
        func find(_ change: (inout UpdateObstacle.Facts) -> Void) -> UpdateObstacle? {
            var facts = UpdateObstacle.Facts(
                isRelease: true, path: "/Applications/Cadence.app", isOnReadOnlyDisk: false,
                canReplace: true)
            change(&facts)
            return UpdateObstacle.find(facts)
        }
        #expect(find { _ in } == nil)
        #expect(find { $0.isRelease = false } == .developmentBuild)
        #expect(
            find {
                $0.path = "/private/var/folders/x/AppTranslocation/1/d/Cadence.app"
                $0.isOnReadOnlyDisk = true
            } == .temporaryPlace)
        #expect(find { $0.isOnReadOnlyDisk = true; $0.canReplace = false } == .readOnlyDisk)
        #expect(find { $0.canReplace = false } == .folderNotWritable)
    }
}
