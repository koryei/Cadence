/// Decides whether a name found by sound may be written in place of the words
/// the model produced.
///
/// This is the part that decides whether the work is good or harmful. Every
/// rule can only say no, so a mistake anywhere in here leaves the text as it
/// was rather than putting a wrong word in someone's message. The rules are
/// tried cheapest first, and each has its own reason, so a test can show not
/// just that nothing changed but which rule stopped it.
struct ContextGuard {
    /// Why a name that sounds right is still not written.
    enum Refusal: String, Equatable {
        /// The words are too short to be told apart from everything else.
        case tooFewLetters
        /// The span has a different number of letters from the name, so the
        /// model heard something else.
        case wrongLength
        /// The person chose this spelling themselves.
        case personalSpelling
        /// The word is used as an ordinary one: "the cursor", "to react".
        case ordinaryUse
        /// The text is code, and only the capitals would change.
        case caseMatters
        /// The words are written in capitals, as in a heading or an old book.
        case allCapitals
        /// Nothing but "the", "of", "in" and the like.
        case onlyFunctionWords
        /// The text already reads exactly as the name is spelled.
        case alreadySpelledThatWay
        /// The match rests on a key of three letters or fewer, which is too
        /// coarse to tell the name from ordinary words of the same sound.
        case shortSound
        /// The words sound like the name but are spelled too differently to be
        /// the same word: a key of consonants is lossy, so "opened" and
        /// "Ubuntu" share one while sharing almost no letters.
        case tooManyLetterChanges
        /// The name sounds like ordinary English and the sentence gives no
        /// reason to think the name is meant.
        case needsContext
        /// The name sounds like ordinary English, a verb's object comes next,
        /// and no other word in the sentence argues for the name: "mark the
        /// boxes" is not a note to Mark.
        case followedByAVerb
    }

    /// A name is never written over words with fewer letters than this. One and
    /// two letters sound like too much of the language to mean one thing.
    static let fewestLetters = 3

    /// How many letters may change and still be the same word heard wrong.
    /// Two covers "github" and "githab", and "anthropik" and "anthropic".
    /// Three covers too much: "tale and" and "tailwind" are also three apart.
    /// A form further away than this needs a line of its own in the name list,
    /// which is what "clawed code" has.
    static let mostLetterChanges = 2

    let lexicon: Lexicon
    let context: Respeller.Context
    let text: SpokenText

    /// The longest span starting at `start` that may be replaced, or nil.
    ///
    /// The words are joined into one run of letters, as they are said, and the
    /// shorter spans are read off the front of that run rather than built again.
    /// Longest is tried first, so "Claude Code" wins over anything found inside
    /// it.
    func match(at start: Int) -> (length: Int, spelling: String)? {
        var joined: [UInt8] = []
        joined.reserveCapacity(32)
        var ends: [Int] = []
        let available = min(lexicon.maximumWords, text.units.count - start)
        for length in 1...max(1, available) {
            // A comma or a full stop is a real break, so joining stops there.
            if length > 1, !text.canJoin(start + length - 2) { break }
            joined.append(contentsOf: text.units[start + length - 1].letterBytes)
            ends.append(joined.count)
            // Anything longer only gets longer, so the walk can stop here.
            if joined.count > lexicon.longestFormLetters + 1 { break }
        }
        for length in stride(from: ends.count, through: 1, by: -1) {
            let letters = joined[0..<ends[length - 1]]
            guard letters.count >= Self.fewestLetters else { continue }
            let key = DoubleMetaphone.key(of: Array(letters))
            for sighting in lexicon.sightings(ofSound: key) {
                if refusal(sighting, at: start, length: length) == nil {
                    return (length, lexicon.entries[sighting.entry].spelling)
                }
            }
        }
        return nil
    }

    /// The first rule that stops a name being written, or nil when none does.
    func refusal(_ sighting: Lexicon.Sighting, at start: Int, length: Int) -> Refusal? {
        let units = text.units[start..<start + length]
        let letters = text.letters(from: start, to: start + length)
        let entry = lexicon.entries[sighting.entry]
        let written = units.map(\.stem).joined(separator: " ")

        if letters.count < Self.fewestLetters { return .tooFewLetters }
        // Capitals are the only case rule here, and it can only say no. A
        // capital never proves a name is meant: the first word of a sentence is
        // always capitalised, an old book or a heading is all capitals, and the
        // model already capitalises any name it recognised. So "Mark the boxes"
        // stays a verb, and so does "MARK THE BOXES".
        if units.contains(where: { context.kept.contains($0.letters) }) {
            return .personalSpelling
        }
        if units.allSatisfy(\.isAllCaps) { return .allCapitals }
        if length > 1, units.allSatisfy({ FunctionWords.all.contains($0.letters) }) {
            return .onlyFunctionWords
        }
        // A letter or two of difference is how mishearing shows up: "tale" for
        // "tail", "schmidt" for "smith". More than that is a different word
        // altogether, and only an entry that lists it explicitly may match it.
        if abs(letters.count - sighting.letters.count) > 1 { return .wrongLength }
        if written == entry.spelling { return .alreadySpelledThatWay }
        // A key of three sounds or fewer covers a lot of English: "reads",
        // "red is" and "Redis" all come out as "RTS", and "up", "app" and
        // "Whop" as "AP". For those, only the same letters may pass, which
        // still fixes the capital and lets "Whop" win over "whop".
        if DoubleMetaphone.key(of: letters).shortest <= 3, letters != sighting.letters {
            return .shortSound
        }
        // Sounding alike finds the candidate; the letters decide. Without this,
        // any pair of English words with the same consonants fits: "opened" and
        // "Ubuntu" are both "APNT".
        if letters.editDistance(to: sighting.letters) > Self.mostLetterChanges {
            return .tooManyLetterChanges
        }
        let isOnlyAboutCapitals = length == 1
            && letters == entry.spelling.filter { $0.isLetter || $0.isNumber }.lowercased()
        if context.keepsCase, isOnlyAboutCapitals { return .caseMatters }
        if entry.needsContext {
            if !hasContext(for: entry, at: start, length: length) { return .needsContext }
            // A name is not followed by "the" or "it"; a verb is. This keeps
            // "hi, mark the boxes" from becoming a greeting to Mark, which no
            // list of context words can tell apart from "hi mark, can you".
            if let next = nextWord(after: start + length),
                FunctionWords.afterAVerb.contains(next)
            {
                return .followedByAVerb
            }
            if isOnlyAboutCapitals, isUsedAsAWord(entry, at: start, length: length) {
                return .ordinaryUse
            }
        }
        return nil
    }

    /// "Move the cursor in the editor" has the right words around it, and still
    /// means no product. The words directly beside the name tell more: something
    /// that takes "the" or "to" is a thing or an action, unless the next word
    /// belongs to the product, as in "the Slack channel". And a brand is not
    /// followed by "in" or "to", as in "zoom in" and "react to".
    private func isUsedAsAWord(_ entry: LexiconEntry, at start: Int, length: Int) -> Bool {
        let next = nextWord(after: start + length)
        if let next, entry.contextWords.contains(next) { return false }
        if let next, FunctionWords.afterAWord.contains(next) { return true }
        guard start > 0, !text.endsSentence(start - 1) else { return false }
        return FunctionWords.beforeAWord.contains(text.units[start - 1].letters)
    }

    /// Whether the sentence, the app or the words taken from the screen show
    /// this name is meant.
    private func hasContext(for entry: LexiconEntry, at start: Int, length: Int) -> Bool {
        // Words inside the name cannot vouch for the name: "code" is part of
        // "Claude Code" and proves nothing on its own.
        for index in sentence(around: start, length: length)
        where !(start..<start + length).contains(index) {
            if entry.contextWords.contains(text.units[index].letters) { return true }
        }
        return isNamedByWhatIsOnScreen(entry)
    }

    /// The app in front and the words taken from the screen name this thing.
    private func isNamedByWhatIsOnScreen(_ entry: LexiconEntry) -> Bool {
        let wanted = Set(entry.forms.map { $0.filter { $0.isLetter || $0.isNumber }.lowercased() })
        if let appName = context.appName,
            wanted.contains(appName.filter { $0.isLetter || $0.isNumber }.lowercased())
        {
            return true
        }
        for term in context.harvested {
            let letters = term.filter { $0.isLetter || $0.isNumber }.lowercased()
            if wanted.contains(letters) { return true }
        }
        return false
    }

    /// The letters of the word after the span, when one follows in the same
    /// sentence.
    private func nextWord(after end: Int) -> String? {
        guard end < text.units.count, !text.endsSentence(end - 1) else { return nil }
        return text.units[end].letters
    }

    /// The words of the sentence the span sits in.
    private func sentence(around start: Int, length: Int) -> Range<Int> {
        var first = start
        while first > 0, !text.endsSentence(first - 1) { first -= 1 }
        var last = start + length
        while last < text.units.count, !text.endsSentence(last - 1) { last += 1 }
        return first..<last
    }
}
