import CadenceCore
import Darwin
import Foundation

/// Puts a new version in the place of the installed one.
///
/// The new app is first copied next to the installed one and checked there. Then the
/// two change places in a single step, which macOS either does completely or not at
/// all. So at every moment there is a whole, working app under the usual name.
struct UpdateInstaller: Sendable {
    private static let stagingPrefix = ".cadence-update."

    let app: URL
    let identity: AppIdentity
    let version: AppVersion
    /// A private folder for the downloaded disk image.
    let workFolder: URL

    /// - Throws: `UpdateObstacle` if this copy cannot be updated where it is.
    init(
        app: URL, identity: AppIdentity?, version: AppVersion?, workFolder: URL
    ) throws(UpdateObstacle) {
        let files = FileManager.default
        let disk = try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey])
        let obstacle = UpdateObstacle.find(
            .init(
                isRelease: identity != nil && version != nil && app.pathExtension == "app",
                path: app.path,
                isOnReadOnlyDisk: disk?.volumeIsReadOnly == true,
                canReplace: files.isWritableFile(atPath: app.deletingLastPathComponent().path)
                    && files.isWritableFile(atPath: app.path)))
        if let obstacle { throw obstacle }
        guard let identity, let version else { throw .developmentBuild }
        self.app = app
        self.identity = identity
        self.version = version
        self.workFolder = workFolder
    }

    /// Removes what an interrupted update left behind, including the old version
    /// after a successful one.
    func cleanUp() {
        DiskImage.close(at: mountPoint)
        try? FileManager.default.removeItem(at: workFolder)
        let folder = app.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(Self.stagingPrefix) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// An empty place for the disk image.
    func imageFile() throws -> URL {
        cleanUp()
        try PrivateFiles.createDirectory(workFolder)
        return workFolder.appendingPathComponent("Cadence.dmg")
    }

    /// Opens the disk image and checks and copies the app inside. Changes nothing
    /// about the installed app.
    func prepare(_ image: URL, version: AppVersion) throws -> PreparedUpdate {
        defer { try? FileManager.default.removeItem(at: workFolder) }
        try DiskImage.open(image, at: mountPoint)
        defer { DiskImage.close(at: mountPoint) }
        let offered = mountPoint.appendingPathComponent("Cadence.app")
        try check(offered, is: version)

        let staging = app.deletingLastPathComponent()
            .appendingPathComponent(Self.stagingPrefix + UUID().uuidString)
        let update = PreparedUpdate(
            version: version, installer: self, staging: staging,
            copy: staging.appendingPathComponent("Cadence.app"))
        do {
            try FileManager.default.createDirectory(
                at: staging, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            try FileManager.default.copyItem(at: offered, to: update.copy)
            try Self.flush(update.copy)
            try check(update.copy, is: version)
        } catch {
            update.discard()
            throw Self.explain(error)
        }
        return update
    }

    /// The version comes from inside the signed app. Otherwise the site could offer
    /// an old version, with a flaw that has since been fixed, under a new number.
    fileprivate func check(_ url: URL, is version: AppVersion) throws(UpdateFailure) {
        let kind = try? FileManager.default.attributesOfItem(atPath: url.path)[.type]
        guard kind as? FileAttributeType == .typeDirectory else { throw .wrongSignature }
        let info = try identity.check(url)
        guard info["CFBundleShortVersionString"] as? String == version.description else {
            throw .wrongFile
        }
        // An app this Mac cannot open must not replace one that works.
        if let needed = info["LSMinimumSystemVersion"] as? String, !Self.runs(needed) {
            throw .needsNewerMacOS(needed)
        }
    }

    private var mountPoint: URL { workFolder.appendingPathComponent("image") }

    private static func runs(_ needed: String) -> Bool {
        let parts = needed.split(separator: ".").compactMap { Int($0) } + [0, 0, 0]
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(
            .init(majorVersion: parts[0], minorVersion: parts[1], patchVersion: parts[2]))
    }

    /// Makes sure the copy has reached the disk before it can take the app's place,
    /// so that a power cut cannot leave an app with missing pieces.
    private static func flush(_ folder: URL) throws {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
        while let file = files?.nextObject() as? URL {
            guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                continue
            }
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            try PrivateFiles.flush(handle)
        }
    }

    private static func explain(_ error: any Error) -> UpdateFailure {
        switch error {
        case let failure as UpdateFailure: failure
        case CocoaError.fileWriteOutOfSpace: .diskFull
        default: .notReplaced
        }
    }
}

/// A checked copy of the new version, waiting next to the installed one.
struct PreparedUpdate: Sendable {
    let version: AppVersion
    fileprivate let installer: UpdateInstaller
    fileprivate let staging: URL
    let copy: URL

    /// Puts the new version in place. The old one stays next to it until `cleanUp`.
    func install() throws(UpdateFailure) {
        // It may have waited for days, so check it once more.
        try installer.check(copy, is: version)
        // The person may have replaced or removed the app themselves in the meantime.
        guard let installed = try? installer.identity.check(installer.app),
            installed["CFBundleShortVersionString"] as? String == installer.version.description
        else { throw .notReplaced }
        try changePlaces()
        do {
            try installer.check(installer.app, is: version)
        } catch {
            try changePlaces()
            throw error
        }
    }

    /// Puts the old version back.
    func undo() throws(UpdateFailure) { try changePlaces() }

    func discard() { try? FileManager.default.removeItem(at: staging) }

    private func changePlaces() throws(UpdateFailure) {
        guard renamex_np(copy.path, installer.app.path, UInt32(RENAME_SWAP)) != 0 else { return }
        throw errno == EPERM || errno == EACCES ? .blockedByMacOS : .notReplaced
    }
}

/// Opens disk images without showing them to the person.
enum DiskImage {
    static func open(_ image: URL, at folder: URL) throws(UpdateFailure) {
        let result = hdiutil([
            "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", folder.path,
            image.path,
        ])
        guard result else { throw .wrongFile }
    }

    static func close(at folder: URL) {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        if !hdiutil(["detach", "-quiet", folder.path]) {
            _ = hdiutil(["detach", "-quiet", "-force", folder.path])
        }
    }

    private static func hdiutil(_ arguments: [String]) -> Bool {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        tool.arguments = arguments
        // Nobody is there to answer a question, such as a licence to agree to.
        tool.standardInput = FileHandle.nullDevice
        tool.standardOutput = FileHandle.nullDevice
        tool.standardError = FileHandle.nullDevice
        guard (try? tool.run()) != nil else { return false }
        tool.waitUntilExit()
        return tool.terminationStatus == 0
    }
}
