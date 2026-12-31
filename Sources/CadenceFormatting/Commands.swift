/// Writes spoken commands the way they are typed.
enum Commands {
    /// Whisper hears "git" as "get". These words almost never follow a real "get".
    private static let onlyAfterGit: Set<String> = ["commit", "rebase", "stash", "clone"]
    /// "Get commit access" is English after all.
    private static let endsTheDoubt: Set<String> = [
        "access", "rights", "history", "message", "messages", "hash", "hashes", "info",
    ]

    /// "get commit" becomes "git commit", and "dash dash force" becomes "--force".
    static func repairTerms(in fragments: inout [Fragment]) {
        for index in fragments.indices.dropLast()
        where fragments[index].key == "get" && fragments[index].mark.isEmpty
            && onlyAfterGit.contains(fragments[index + 1].key)
        {
            if index + 2 < fragments.count, endsTheDoubt.contains(fragments[index + 2].key) {
                continue
            }
            fragments[index].text = fragments[index].text.replacing("et", with: "it")
        }

        var index = 0
        while index + 2 < fragments.count {
            if fragments[index].text.asciiLowercase == "dash",
                fragments[index + 1].text.asciiLowercase == "dash",
                fragments[index + 2].isPlainWord, fragments[index + 2].openingMark.isEmpty
            {
                fragments[index + 2].text = "--" + fragments[index + 2].text
                fragments[index + 2].spacing = fragments[index].spacing
                fragments.removeSubrange(index...(index + 1))
            }
            index += 1
        }
    }

    /// Programs that are not English words.
    private static let programs: Set<String> = [
        "cd", "ls", "sudo", "ssh", "curl", "grep", "mkdir", "chmod", "npx",
    ]
    /// Programs that need a familiar second word to be sure.
    private static let subcommands: [String: Set<String>] = [
        "git": [
            "add", "branch", "checkout", "clone", "commit", "diff", "fetch", "init", "log",
            "merge", "pull", "push", "rebase", "reset", "restore", "show", "stash", "status",
            "switch", "tag",
        ],
        "npm": ["install", "run", "start", "test", "init", "publish", "ci"],
        "pnpm": ["install", "run", "start", "test", "add", "dev"],
        "yarn": ["install", "add", "build", "dev"],
        "docker": ["build", "compose", "exec", "images", "logs", "ps", "pull", "push", "run"],
        "kubectl": ["apply", "delete", "describe", "get", "logs"],
        "brew": ["install", "update", "upgrade", "uninstall"],
        "cargo": ["build", "run", "test", "check"],
        "swift": ["build", "run", "test", "package"],
        "pip": ["install", "freeze", "uninstall"],
    ]
    /// Words that show someone is writing about a command, not writing one.
    private static let prose: Set<String> = [
        "a", "an", "the", "is", "are", "was", "were", "it", "that", "this", "my", "we", "i",
        "you", "to", "and", "for", "with", "not", "please", "should", "can", "does",
        "failed", "fails", "because", "when", "if",
    ]

    /// "Git status." becomes "git status", if the whole text is one command.
    static func writeAsCommand(_ fragments: inout [Fragment]) {
        let first = fragments[0]
        let second = fragments.count > 1 ? fragments[1].key : ""
        guard first.mark.isEmpty || fragments.count == 1,
            programs.contains(first.key) || subcommands[first.key]?.contains(second) == true,
            fragments.dropLast().allSatisfy(\.mark.isEmpty),
            !fragments[fragments.count - 1].mark.contains("?"),
            // "dash a" and "dash i" are options.
            !fragments.indices.contains(where: {
                prose.contains(fragments[$0].key) && ($0 == 0 || fragments[$0 - 1].key != "dash")
            })
        else { return }

        fragments[0].text = first.text.asciiLowercase
        // "git add ." keeps its full stop, which stands on its own there.
        let last = fragments.count - 1
        if !fragments[last].stem.isEmpty, fragments[last].mark == "." {
            fragments[last].text.removeLast()
        }
        var index = 1
        while index + 1 < fragments.count {
            // Not "-l", which has its dash already.
            if fragments[index].key == "dash", fragments[index + 1].stem.count == 1,
                fragments[index + 1].openingMark.isEmpty
            {
                fragments[index + 1].text = "-" + fragments[index + 1].text
                fragments.remove(at: index)
            }
            index += 1
        }
    }
}
