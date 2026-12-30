/// Turns commands that were spoken out loud into the characters they name.
///
/// "Are you coming, question mark" becomes "Are you coming?", and the words
/// themselves disappear. The hard part is not the replacement but knowing when
/// not to make it: "the Jurassic period" and "a new line of products" are
/// ordinary sentences, and a formatter that mangles them is worse than one that
/// does nothing.
///
/// A command therefore fires only when the person clearly set it apart, with a
/// mark or a line break on both sides, the way a dictated command is usually
/// written down: "Hello, period, goodbye". "Hello period", with no mark either
/// side, is left alone. That misses some real commands, and it is the safer
/// way to be wrong.
///
/// Two more things keep the words. A command with nothing in front of it has
/// nothing to act on: "Period, that's final". And a list may name the thing
/// itself: "cramps, period, and bloating". "Colon" and "bullet" are not commands
/// at all for that reason: "liver, colon, lungs" must not lose an organ, and
/// Whisper writes most colons on its own.
enum VoiceCommands {
    static func apply(to fragments: inout [Fragment]) {
        var index = 0
        while index < fragments.count {
            guard let command = command(at: index, in: fragments),
                isSetOff(at: index, length: command.words.count, in: fragments)
            else {
                index += 1
                continue
            }
            switch command.effect {
            case .mark(let mark):
                insert(mark, at: index, length: command.words.count, in: &fragments)
                index += 1
            case .line, .paragraph, .bullet:
                breakLine(
                    command.effect, at: index, length: command.words.count, in: &fragments)
                // The words after the command may be another command.
                // Removing this one always shortens the text, so this ends.
            }
        }
    }

    // MARK: - The commands

    private enum Effect: Equatable {
        case mark(String)
        case line
        case paragraph
        case bullet
    }

    private struct Command {
        let words: [String]
        let effect: Effect
    }

    private static let commands: [Command] = [
        Command(words: ["new", "paragraph"], effect: .paragraph),
        Command(words: ["new", "line"], effect: .line),
        Command(words: ["bullet", "point"], effect: .bullet),
        Command(words: ["question", "mark"], effect: .mark("?")),
        Command(words: ["comma"], effect: .mark(",")),
        Command(words: ["period"], effect: .mark(".")),
    ]

    private static func command(at index: Int, in fragments: [Fragment]) -> Command? {
        for command in commands {
            let end = index + command.words.count
            guard end <= fragments.count else { continue }
            let matches = command.words.enumerated().allSatisfy { offset, word in
                fragments[index + offset].key == word
            }
            if matches { return command }
        }
        return nil
    }

    // MARK: - Being set apart

    private static func isSetOff(at index: Int, length: Int, in fragments: [Fragment]) -> Bool {
        let end = index + length
        guard index > 0 else { return false }
        if end < fragments.count, ["and", "or"].contains(fragments[end].key) { return false }
        return startsPhrase(at: index, in: fragments) && endsPhrase(after: end, in: fragments)
    }

    private static func startsPhrase(at index: Int, in fragments: [Fragment]) -> Bool {
        if fragments[index].spacing != .space { return true }
        if !fragments[index].openingMark.isEmpty { return true }
        guard let last = fragments[index - 1].text.last else { return true }
        return ",;:.?!".contains(last)
    }

    private static func endsPhrase(after end: Int, in fragments: [Fragment]) -> Bool {
        guard end < fragments.count else { return true }
        if fragments[end].spacing != .space { return true }
        if !fragments[end].openingMark.isEmpty { return true }
        // A mark written straight after the command word, as in "period,".
        return !fragments[end - 1].mark.isEmpty
    }

    // MARK: - Writing the result

    private static func insert(
        _ mark: String, at index: Int, length: Int, in fragments: inout [Fragment]
    ) {
        fragments.removeSubrange(index..<(index + length))
        if index > 0 {
            // The comma that set the command off marked the pause, not a list.
            fragments[index - 1].dropTrailingPauseMark()
            // "Hello. Period, goodbye" must not become "Hello.. goodbye".
            if fragments[index - 1].text.hasSuffix(mark) { return }
        }
        fragments.insert(Fragment(mark, spacing: .none), at: index)
    }

    private static func breakLine(
        _ effect: Effect, at index: Int, length: Int, in fragments: inout [Fragment]
    ) {
        if index > 0 {
            completeTheSentence(at: index - 1, effect: effect, in: &fragments)
        }
        fragments.removeSubrange(index..<(index + length))
        guard index < fragments.count else { return }

        let wanted: Fragment.Spacing = effect == .paragraph ? .paragraph : .line
        if fragments[index].spacing == .space
            || (wanted == .paragraph && fragments[index].spacing == .line)
        {
            fragments[index].spacing = wanted
        }
        if effect == .bullet {
            // The dash is a word of its own, so that text written here reads
            // back exactly as it would have if it had been dictated.
            fragments[index].spacing = .space
            fragments.insert(Fragment("-", spacing: wanted), at: index)
        }
    }

    /// A line break needs a sentence to start from. When the speaker only put a
    /// comma before the command, the comma was marking the pause: a full stop
    /// is what a writer would have put there, and without it the word after the
    /// break has no sentence to begin.
    ///
    /// A paragraph break is left as it is. "Dear Sam," and "To whom it may
    /// concern," are followed by a paragraph, and a paragraph always survives,
    /// so nothing is lost by leaving the comma alone.
    private static func completeTheSentence(
        at index: Int, effect: Effect, in fragments: inout [Fragment]
    ) {
        let endsWithPauseMark = fragments[index].text.last.map { ",;:".contains($0) } ?? false
        // A paragraph break keeps the mark in front of it: "Dear Sam," and "To
        // whom it may concern," are followed by a paragraph, and a paragraph
        // always survives, so nothing is lost by leaving the comma alone.
        guard endsWithPauseMark, fragments[index].hasLetterOrNumber, effect != .paragraph else {
            return
        }
        fragments[index].dropTrailingPauseMark()
        // Each item of a list follows the one before it, so only the first one
        // takes the colon that introduces the list.
        if effect == .bullet {
            guard !isPartOfList(at: index, in: fragments) else { return }
            fragments[index].text += ":"
        } else {
            fragments[index].text += "."
        }
    }

    private static func isPartOfList(at index: Int, in fragments: [Fragment]) -> Bool {
        index > 0 && fragments[index - 1].isBulletMarker
    }
}
