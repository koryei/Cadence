import CadenceFormatting

/// The app that will get the text, as it was at the key press.
public struct FrontApp: Sendable, Equatable {
    public let bundleID: String
    /// Used for browsers only, where it names the site.
    public var windowTitle: String?

    public init(bundleID: String, windowTitle: String? = nil) {
        self.bundleID = bundleID
        self.windowTitle = windowTitle
    }
}

/// A style the person chose for one app.
public struct StyleChoice: Codable, Sendable, Equatable, Identifiable {
    public let bundleID: String
    public let appName: String
    public var style: WritingStyle

    public var id: String { bundleID }

    public init(bundleID: String, appName: String, style: WritingStyle) {
        self.bundleID = bundleID
        self.appName = appName
        self.style = style
    }
}

extension Settings {
    /// The person's own choice first, then what is known about the app. An unknown
    /// app gets plain text.
    public func style(for app: FrontApp?) -> WritingStyle {
        guard let app else { return .plain }
        if let choice = styleChoices.first(where: { $0.bundleID == app.bundleID }) {
            return choice.style
        }
        return switch AppKind(app) {
        case .code: .code
        case .terminal: .terminal
        case .email: .email
        case .chat: isCasualInChat ? .casual : .plain
        case nil: .plain
        }
    }
}

enum AppKind: Equatable {
    case code, terminal, email, chat

    init?(_ app: FrontApp) {
        if let kind = Self.apps[app.bundleID] {
            self = kind
        } else if app.bundleID.hasPrefix("com.jetbrains.") {
            self = .code
        } else if Self.browsers.contains(app.bundleID), let title = app.windowTitle,
            let kind = Self.kind(ofTab: title)
        {
            self = kind
        } else {
            return nil
        }
    }

    /// "Inbox (3) - sam@example.com - Gmail": the site is one whole part of the
    /// title. A page about "Slack tips" does not count.
    private static func kind(ofTab title: String) -> AppKind? {
        var parts: [String] = []
        var part = ""
        for word in title.split(separator: " ") {
            if ["-", "–", "—", "|", "•", "·"].contains(word) {
                parts.append(part)
                part = ""
            } else if !(part.isEmpty && word.first == "(") {
                // Leaves out the unread count in "(3) WhatsApp".
                part += part.isEmpty ? word : " " + word
            }
        }
        parts.append(part)
        return parts.lazy.compactMap { sites[$0] }.first
    }

    private static let sites: [String: AppKind] = [
        "Gmail": .email, "Outlook": .email, "Proton Mail": .email, "Fastmail": .email,
        "iCloud Mail": .email, "Yahoo Mail": .email,
        "Slack": .chat, "Discord": .chat, "WhatsApp": .chat, "WhatsApp Web": .chat,
        "Messenger": .chat, "Telegram Web": .chat, "Microsoft Teams": .chat,
        "Google Chat": .chat,
    ]

    private static let browsers: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox",
        "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser",
        "company.thebrowser.dia", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
        "app.zen-browser.zen",
    ]

    private static let apps: [String: AppKind] = [
        "com.apple.dt.Xcode": .code, "com.microsoft.VSCode": .code,
        "com.microsoft.VSCodeInsiders": .code, "com.vscodium": .code,
        "com.todesktop.230313mzl4w4u92": .code,  // Cursor
        "com.exafunction.windsurf": .code, "dev.zed.Zed": .code,
        "com.sublimetext.4": .code, "com.panic.Nova": .code, "com.google.android.studio": .code,

        "com.apple.Terminal": .terminal, "com.googlecode.iterm2": .terminal,
        "com.mitchellh.ghostty": .terminal, "dev.warp.Warp-Stable": .terminal,
        "net.kovidgoyal.kitty": .terminal, "org.alacritty": .terminal,
        "com.github.wez.wezterm": .terminal,

        "com.apple.mail": .email, "com.microsoft.Outlook": .email,
        "com.readdle.SparkDesktop": .email, "com.superhuman.electron": .email,
        "com.mimestream.Mimestream": .email, "org.mozilla.thunderbird": .email,

        "com.apple.MobileSMS": .chat, "com.tinyspeck.slackmacgap": .chat,
        "com.hnc.Discord": .chat, "net.whatsapp.WhatsApp": .chat, "ru.keepcoder.Telegram": .chat,
        "org.whispersystems.signal-desktop": .chat, "com.microsoft.teams2": .chat,
        "com.facebook.archon": .chat,
    ]
}
