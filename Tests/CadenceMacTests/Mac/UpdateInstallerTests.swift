import Foundation
import Testing

@testable import CadenceMac

/// Replaces real, signed apps, in a scratch folder only. `scripts/check_update.sh`
/// builds and signs them with throwaway certificates and then runs these tests.
/// One at a time, because macOS is slow to handle many disk images at once.
@Suite(.serialized, .enabled(if: fixtures != nil), .timeLimit(.minutes(2)))
struct UpdateInstallerTests {
    private let folder: ScratchFolder
    private let apps: URL
    private let installed: URL
    private let newer = AppVersion("2.0.0")!

    init() throws {
        folder = try ScratchFolder()
        apps = folder.file("Apps")
        installed = apps.appendingPathComponent("Cadence.app")
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture("installed"), to: installed)
    }

    private func fixture(_ name: String) throws -> URL {
        try #require(fixtures).appendingPathComponent("\(name).app")
    }

    private func installer(at app: URL? = nil) throws -> UpdateInstaller {
        let app = app ?? installed
        return try UpdateInstaller(
            app: app, identity: AppIdentity(app: app), version: AppVersion("1.0.0"),
            workFolder: folder.file("Work"))
    }

    /// A disk image like the published ones, with one of the apps inside.
    private func image(
        of name: String, change: (URL) throws -> Void = { _ in }
    ) throws -> URL {
        let content = folder.file("Content \(UUID().uuidString)")
        let app = content.appendingPathComponent("Cadence.app")
        try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture(name), to: app)
        try change(app)
        let image = folder.file("\(UUID().uuidString).dmg")
        try run("/usr/bin/hdiutil", "create", "-quiet", "-srcfolder", content.path, image.path)
        return image
    }

    private func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "\(tool) \(arguments)")
    }

    private func version(of app: URL) throws -> String? {
        let info = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        let values = try PropertyListSerialization.propertyList(from: info, format: nil)
        return (values as? [String: Any])?["CFBundleShortVersionString"] as? String
    }

    /// The old app is whole and in its place, and nothing else was left behind.
    private func expectUntouched() throws {
        #expect(try version(of: installed) == "1.0.0")
        try run("/usr/bin/codesign", "--verify", "--strict", "--deep", installed.path)
        #expect(try FileManager.default.contentsOfDirectory(atPath: apps.path) == ["Cadence.app"])
        #expect(!FileManager.default.fileExists(atPath: folder.file("Work").path))
    }

    private func expectRefused(
        _ image: URL, as version: String = "2.0.0", _ reason: UpdateFailure
    ) throws {
        let version = try #require(AppVersion(version))
        #expect(throws: reason) { try installer().prepare(image, version: version) }
        try expectUntouched()
    }

    // MARK: - What must work

    @Test func aNewerVersionTakesThePlaceOfTheOldOne() throws {
        let identity = try #require(AppIdentity(app: installed))
        let installer = try installer()
        let update = try installer.prepare(image(of: "newer"), version: newer)
        // Preparing changes nothing yet.
        #expect(try version(of: installed) == "1.0.0")

        try update.install()
        #expect(try version(of: installed) == "2.0.0")
        try run("/usr/bin/codesign", "--verify", "--strict", "--deep", installed.path)
        // The same rule and certificate, by which macOS keeps the permissions.
        #expect(AppIdentity(app: installed) == identity)
        // Until the new version has started, the old one is still there.
        #expect(try version(of: update.copy) == "1.0.0")

        installer.cleanUp()
        #expect(try FileManager.default.contentsOfDirectory(atPath: apps.path) == ["Cadence.app"])
    }

    @Test func theOldVersionCanGoBack() throws {
        let update = try installer().prepare(image(of: "newer"), version: newer)
        try update.install()
        try update.undo()
        update.discard()
        try expectUntouched()
    }

    @Test func leftoversOfAnInterruptedUpdateAreRemoved() throws {
        _ = try installer().prepare(image(of: "newer"), version: newer)
        #expect(try FileManager.default.contentsOfDirectory(atPath: apps.path).count == 2)
        // Cadence was closed here and opened again.
        try installer().cleanUp()
        try expectUntouched()
    }

    // MARK: - What must be refused

    /// The other certificate even has the same name.
    @Test func anAppSignedBySomeoneElseIsRefused() throws {
        try expectRefused(image(of: "stranger"), .wrongSignature)
    }

    @Test func anAppWithoutACertificateIsRefused() throws {
        try expectRefused(image(of: "adhoc"), .wrongSignature)
    }

    @Test(arguments: [
        "Contents/MacOS/Cadence", "Contents/Helpers/whisper_blood", "Contents/Info.plist",
        "Contents/Resources/Licences/README.txt",
    ])
    func aChangedFileIsRefused(path: String) throws {
        let image = try image(of: "newer") { app in
            let file = app.appendingPathComponent(path)
            var content = try Data(contentsOf: file)
            // In the middle, where it does not merely damage the end of the file.
            content[content.count / 2] ^= 1
            try content.write(to: file)
        }
        try expectRefused(image, .wrongSignature)
    }

    @Test func anAddedFileIsRefused() throws {
        let image = try image(of: "newer") { app in
            try Data("#!/bin/sh".utf8).write(
                to: app.appendingPathComponent("Contents/Helpers/extra"))
        }
        try expectRefused(image, .wrongSignature)
    }

    @Test func aProgramFromAnotherAppIsRefused() throws {
        let stranger = try fixture("stranger")
        let image = try image(of: "newer") { app in
            let helper = "Contents/Helpers/whisper_blood"
            try FileManager.default.removeItem(at: app.appendingPathComponent(helper))
            try FileManager.default.copyItem(
                at: stranger.appendingPathComponent(helper), to: app.appendingPathComponent(helper))
        }
        try expectRefused(image, .wrongSignature)
    }

    /// Correctly signed, but really an older version with a newer number on the label.
    @Test func anOlderVersionInDisguiseIsRefused() throws {
        try expectRefused(image(of: "older"), .wrongFile)
    }

    @Test func aVersionForANewerMacOSIsRefused() throws {
        try expectRefused(image(of: "future"), .needsNewerMacOS("99.0"))
    }

    @Test func aFileThatIsNoDiskImageIsRefused() throws {
        try folder.write("not a disk image", to: "broken.dmg")
        try expectRefused(folder.file("broken.dmg"), .imageNotOpened)
    }

    @Test func aCopyThatWasChangedWhileWaitingIsRefused() throws {
        let update = try installer().prepare(image(of: "newer"), version: newer)
        try Data("changed".utf8).write(
            to: update.copy.appendingPathComponent("Contents/Resources/Licences/README.txt"))
        #expect(throws: UpdateFailure.wrongSignature) { try update.install() }
        update.discard()
        try expectUntouched()
    }

    /// The person installed another version by hand while the update was waiting.
    @Test func anAppThePersonReplacedIsLeftAlone() throws {
        let update = try installer().prepare(image(of: "newer"), version: newer)
        try FileManager.default.removeItem(at: installed)
        try FileManager.default.copyItem(at: fixture("future"), to: installed)
        #expect(throws: UpdateFailure.notReplaced) { try update.install() }
        #expect(AppIdentity(app: installed) != nil)
        update.discard()
        #expect(try FileManager.default.contentsOfDirectory(atPath: apps.path) == ["Cadence.app"])
    }

    // MARK: - Places

    @Test func aFullDiskLeavesTheOldAppWorking() throws {
        // A small disk of its own, with room for one Cadence but not for two.
        let size = try FileManager.default.subpathsOfDirectory(atPath: installed.path).reduce(0) {
            let file = installed.appendingPathComponent($1).path
            let attributes = try FileManager.default.attributesOfItem(atPath: file)
            return $0 + ((attributes[.size] as? NSNumber)?.intValue ?? 0)
        }
        let disk = folder.file("Small disk")
        try run(
            "/usr/bin/hdiutil", "create", "-quiet", "-fs", "HFS+", "-size", "\(size * 3 / 2 / 1024)k",
            "-volname", "Small", folder.file("small.dmg").path)
        try run(
            "/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-mountpoint", disk.path,
            folder.file("small.dmg").path)
        defer { DiskImage.close(at: disk) }
        let app = disk.appendingPathComponent("Cadence.app")
        try FileManager.default.copyItem(at: installed, to: app)

        let image = try image(of: "newer")
        #expect(throws: UpdateFailure.diskFull) {
            try installer(at: app).prepare(image, version: newer)
        }
        #expect(try version(of: app) == "1.0.0")
        try run("/usr/bin/codesign", "--verify", "--strict", "--deep", app.path)
        let names = try FileManager.default.contentsOfDirectory(atPath: disk.path)
        #expect(!names.contains { $0.hasPrefix(".cadence-update") })
    }

    @Test func anAppOnAReadOnlyDiskIsLeftAlone() throws {
        let disk = folder.file("Read-only disk")
        try DiskImage.open(image(of: "installed"), at: disk)
        defer { DiskImage.close(at: disk) }
        #expect(throws: UpdateObstacle.readOnlyDisk) {
            try installer(at: disk.appendingPathComponent("Cadence.app"))
        }
    }

    @Test func anAppInALockedFolderIsLeftAlone() throws {
        let files = FileManager.default
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: apps.path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: apps.path) }
        #expect(throws: UpdateObstacle.folderNotWritable) { try installer() }
    }

    @Test func aDevelopmentBuildNeverUpdates() throws {
        #expect(try AppIdentity(app: fixture("adhoc")) == nil)
        #expect(throws: UpdateObstacle.developmentBuild) {
            try installer(at: fixture("adhoc"))
        }
    }
}

struct DiskImageTests {
    @Test func aWarningIsNotAFailure() throws {
        try DiskImage.run("/bin/sh", "-c", "echo 'warning: this is deprecated' >&2")
    }

    @Test func aFailureSaysWhy() throws {
        let failure = #expect(throws: DiskImage.ToolFailure.self) {
            try DiskImage.run("/bin/sh", "-c", "echo 'no such image' >&2; exit 3")
        }
        #expect(failure?.description == "sh ended with code 3: no such image")
    }
}

private let fixtures = ProcessInfo.processInfo.environment["CADENCE_UPDATE_FIXTURES"]
    .map { URL(fileURLWithPath: $0) }
