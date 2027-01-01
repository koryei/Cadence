/// Writes web and email addresses that were partly said as words.
///
/// The speech engine writes "example.com" by itself but often leaves the rest as
/// it sounded: "example.com slash help" and "jo.park at example.com". Both words
/// are ordinary English, so each needs a clear sign that an address is meant.
enum Addresses {
    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            joinDomain(at: index, in: &fragments)
            joinMailboxName(at: index, in: &fragments)
            joinPath(after: index, in: &fragments)
            joinEmail(at: index, in: &fragments)
            index += 1
        }
    }

    // MARK: - Web addresses

    /// Words that show "slash" was meant as a word: "example.com slash the old
    /// pages".
    private static let notPathNames: Set<String> = [
        "a", "an", "and", "or", "the", "that", "this", "my", "our", "your", "their", "its",
    ]

    /// "example.com slash help" becomes "example.com/help", as often as "slash"
    /// is said.
    private static func joinPath(after index: Int, in fragments: inout [Fragment]) {
        while index + 2 < fragments.count {
            let address = fragments[index]
            let slash = fragments[index + 1]
            let name = fragments[index + 2]
            guard address.mark.isEmpty, slash.text.lowercased() == "slash",
                slash.spacing == .space, name.spacing == .space, name.openingMark.isEmpty,
                name.isPlainWord, !notPathNames.contains(name.key),
                isWebHost(address.stem.prefix { $0 != "/" })
                    || isNamedPath(at: index, in: fragments)
            else { return }
            let joined = address.text + "/" + name.text
            fragments[index].text = joined
            fragments.removeSubrange((index + 1)...(index + 2))
        }
    }

    private static let pathHolders: Set<String> = [
        "branch", "directory", "drive", "folder", "path", "repo", "repository",
    ]

    /// "the shared drive under reports slash 2025" or "a branch called fix slash
    /// login". Without both words "slash" may be a verb: "branch managers slash
    /// prices".
    private static func isNamedPath(at index: Int, in fragments: [Fragment]) -> Bool {
        guard index >= 2, ["under", "called", "named"].contains(fragments[index - 1].key),
            fragments[index].stem.utf8.allSatisfy({ Fragment.isWordByte($0) || "-_/.".utf8.contains($0) })
        else { return false }
        return fragments[index - 2].mark.isEmpty && pathHolders.contains(fragments[index - 2].key)
    }

    /// The endings common enough that a word with one is surely a web address,
    /// and not a file such as "notes.txt".
    private static let webEndings: Set<String> = [
        "ai", "app", "au", "ca", "co", "com", "de", "dev", "edu", "gov", "info", "io", "me",
        "net", "org", "uk", "us",
    ]

    private static func isWebHost(_ text: Substring) -> Bool {
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let ending = labels.last,
            webEndings.contains(ending.asciiLowercase),
            // "U.S" and the like are abbreviations.
            labels[labels.count - 2].count > 1
        else { return false }
        return labels.allSatisfy { !$0.isEmpty && $0.isPlainWord }
    }

    // MARK: - Spoken dots

    /// Endings that are said as words and are hard to take for anything else.
    private static let spokenEndings: Set<String> = [
        "com", "dev", "edu", "gov", "io", "net", "org",
    ]

    /// Words that show an address is coming, as in "visit example dot com".
    private static let addressCues: Set<String> = [
        "at", "domain", "email", "link", "site", "url", "visit", "website",
    ]

    /// Words that are never the name in front of "dot com": "the dot com boom".
    private static let notHostNames: Set<String> = [
        "a", "about", "an", "another", "at", "big", "domain", "email", "every", "from", "is",
        "link", "new", "no", "of", "old", "on", "site", "the", "this", "that", "url", "visit",
        "was", "website", "went",
    ]

    /// "visit example dot com" becomes "visit example.com".
    private static func joinDomain(at index: Int, in fragments: inout [Fragment]) {
        guard index + 2 < fragments.count, isSpokenDot(at: index + 1, in: fragments),
            spokenEndings.contains(fragments[index + 2].key), fragments[index].isPlainWord,
            !notHostNames.contains(fragments[index].key), hasAddressCue(before: index, in: fragments)
        else { return }
        joinDot(at: index, in: &fragments)
    }

    /// "jo dot park at example.com" becomes "jo.park at example.com" when the
    /// words before say an email address is coming.
    private static func joinMailboxName(at index: Int, in fragments: inout [Fragment]) {
        guard index + 4 < fragments.count, isSpokenDot(at: index + 1, in: fragments),
            fragments[index + 3].key == "at", isWebHost(fragments[index + 4].stem),
            fragments[index].isPlainWord, fragments[index + 2].isPlainWord,
            fragments[index + 2].mark.isEmpty,
            isAskedToWrite(before: index, in: fragments)
                || isNamedEmail(before: index, in: fragments)
        else { return }
        joinDot(at: index, in: &fragments)
    }

    private static func isSpokenDot(at index: Int, in fragments: [Fragment]) -> Bool {
        fragments[index].key == "dot" && fragments[index].mark.isEmpty
            && fragments[index - 1].mark.isEmpty && fragments[index + 1].openingMark.isEmpty
    }

    private static func joinDot(at index: Int, in fragments: inout [Fragment]) {
        let joined = fragments[index].text + "." + fragments[index + 2].text
        fragments[index].text = joined
        fragments.removeSubrange((index + 1)...(index + 2))
    }

    /// A cue right before the name, as in "visit example dot com", or one word
    /// further back, as in "the website is example dot com" and "go to".
    private static func hasAddressCue(before index: Int, in fragments: [Fragment]) -> Bool {
        guard index >= 1, fragments[index - 1].mark.isEmpty else { return false }
        let last = fragments[index - 1].key
        if addressCues.contains(last) { return true }
        guard index >= 2, ["is", "to"].contains(last) else { return false }
        let earlier = fragments[index - 2].key
        return addressCues.contains(earlier) || (last == "to" && earlier == "go")
    }

    // MARK: - Email addresses

    /// Words before "at" that are never the first half of an email address.
    private static let notMailboxes: Set<String> = [
        "me", "us", "him", "her", "them", "it", "that", "this", "the", "my", "work", "home",
        "school", "also", "still",
    ]

    /// "my email is jo.park at example.com" becomes "jo.park@example.com". The
    /// words before must say an email address is coming.
    private static func joinEmail(at index: Int, in fragments: inout [Fragment]) {
        guard index + 2 < fragments.count else { return }
        let mailbox = fragments[index]
        let at = fragments[index + 1]
        let host = fragments[index + 2]
        guard at.text.lowercased() == "at", at.spacing == .space, host.spacing == .space,
            host.openingMark.isEmpty, mailbox.mark.isEmpty,
            isWebHost(host.stem), isMailbox(mailbox.stem),
            !notMailboxes.contains(mailbox.key)
        else { return }
        // "email me at jo at example.com" can only be an address. After "my
        // email is" an ordinary word may follow, as in "is down at example.com",
        // so the name must look like one: "jo.park" or "jpark2".
        let looksLikeAName = mailbox.stem.utf8.contains {
            $0 == 46 || $0 == 95 || (48...57).contains($0)
        }
        guard isAskedToWrite(before: index, in: fragments)
            || (looksLikeAName && isNamedEmail(before: index, in: fragments))
        else { return }
        let joined = mailbox.text + "@" + host.text
        fragments[index].text = joined
        fragments.removeSubrange((index + 1)...(index + 2))
    }

    private static func isMailbox(_ text: Substring) -> Bool {
        // Letters, numbers and . _ + -
        !text.isEmpty
            && text.utf8.allSatisfy {
                Fragment.isWordByte($0) || $0 == 46 || $0 == 95 || $0 == 43 || $0 == 45
            }
    }

    /// "email me at" or "email us at".
    private static func isAskedToWrite(before index: Int, in fragments: [Fragment]) -> Bool {
        index >= 3 && fragments[index - 1].key == "at"
            && ["me", "us"].contains(fragments[index - 2].key)
            && isEmailWord(fragments[index - 3])
    }

    /// "email is", "email address is" or "email's".
    private static func isNamedEmail(before index: Int, in fragments: [Fragment]) -> Bool {
        guard index >= 1 else { return false }
        if ["email's", "email’s"].contains(fragments[index - 1].key) { return true }
        guard index >= 2, fragments[index - 1].key == "is" else { return false }
        if isEmailWord(fragments[index - 2]) { return true }
        return index >= 3 && fragments[index - 2].key == "address"
            && isEmailWord(fragments[index - 3])
    }

    private static func isEmailWord(_ fragment: Fragment) -> Bool {
        ["email", "e-mail"].contains(fragment.key)
    }
}
