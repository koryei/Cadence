/// What Settings says about updates.
public enum UpdateStatus: Sendable, Equatable, CustomStringConvertible {
    case notChecked
    case checking
    case upToDate
    /// Downloaded and checked, and waiting for the person to say go.
    case ready(AppVersion)
    /// The person asked for it, but a dictation is still being written.
    case waitingToInstall(AppVersion)
    case failed(UpdateFailure)
    case unavailable(UpdateObstacle)

    public var description: String {
        switch self {
        case .notChecked: "Not checked since Cadence opened."
        case .checking: "Checking…"
        case .upToDate: "This is the newest version."
        case .ready(let version):
            "Version \(version) is ready to install."
        case .waitingToInstall(let version):
            "Version \(version) installs as soon as you finish dictating."
        case .failed(let failure): failure.description
        case .unavailable(let obstacle): obstacle.description
        }
    }
}

/// Why one attempt to update did not work. The installed version keeps working.
public enum UpdateFailure: Error, Sendable, Equatable, CustomStringConvertible {
    case offline
    case badAnswer
    case wrongFile
    case imageNotOpened
    case wrongSignature
    case needsNewerMacOS(String)
    case diskFull
    case blockedByMacOS
    case notReplaced

    public var description: String {
        switch self {
        case .offline:
            "Cadence couldn't connect. Check your internet connection and try again."
        case .badAnswer:
            "The update site isn't answering properly. Try again later."
        case .wrongFile:
            "The download isn't the published file, so it was not installed. Try again later."
        case .imageNotOpened:
            "The download couldn't be opened, so it was not installed. Try again later."
        case .wrongSignature:
            "The new version isn't signed by the maker of this one, so it was not installed."
        case .needsNewerMacOS(let version):
            "The new version needs macOS \(version) or later."
        case .diskFull:
            "There isn't enough free space on this Mac to update."
        case .blockedByMacOS:
            "macOS didn't let Cadence replace itself. Allow Cadence in System Settings, under Privacy & Security, App Management. Then try again."
        case .notReplaced:
            "The new version couldn't be put in place. You still have the version you had."
        }
    }
}

/// Why this copy of Cadence can never update itself where it is now.
public enum UpdateObstacle: Error, Sendable, Equatable, CustomStringConvertible {
    case developmentBuild
    case temporaryPlace
    case readOnlyDisk
    case folderNotWritable

    /// What is known about the running copy.
    struct Facts {
        /// It has a version number and is signed with a certificate.
        var isRelease: Bool
        var path: String
        var isOnReadOnlyDisk: Bool
        var canReplace: Bool
    }

    static func find(_ facts: Facts) -> UpdateObstacle? {
        if !facts.isRelease { return .developmentBuild }
        // macOS runs a freshly downloaded app from a hidden read-only copy until the
        // person moves it. The real app is elsewhere, and macOS does not say where.
        if facts.path.contains("/AppTranslocation/") { return .temporaryPlace }
        if facts.isOnReadOnlyDisk { return .readOnlyDisk }
        return facts.canReplace ? nil : .folderNotWritable
    }

    public var description: String {
        switch self {
        case .developmentBuild:
            "This is a development build, which does not update itself."
        case .temporaryPlace:
            "Cadence can't update itself here. Quit it, move it to the Applications folder and open it again."
        case .readOnlyDisk:
            "Cadence can't update itself on a read-only disk. Quit it, copy it to the Applications folder and open that copy."
        case .folderNotWritable:
            "Your account can't change apps in this folder. Ask someone who manages this Mac to update Cadence."
        }
    }
}
