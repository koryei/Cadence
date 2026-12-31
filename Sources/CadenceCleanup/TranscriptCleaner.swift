/// Tidies a speech transcript with fixed rules, without changing what was said.
///
/// The rules may remove hesitations, punctuate and format. Whisper already
/// punctuates well, so when a rule is unsure it leaves the text as it is.
/// Cleaning text twice gives the same result as cleaning it once.
///
/// There is deliberately no rule for Whisper's sound labels, such as
/// "[BLANK_AUDIO]", "(silence)" or "♪". The engine fixed in PLAN.md is barred
/// from writing the symbols they need (`SUPPRESS` in its `token_rules.blood`).
/// A different engine may write them, so check again if it is ever replaced.
public enum TranscriptCleaner {
    /// Cleans a transcript, then applies the person's own spellings and snippets.
    ///
    /// The order matters. Cleaning first means its rules cannot alter a chosen
    /// spelling or a snippet's text, and "Um, my address" still counts as the
    /// trigger alone. Snippets come last, so nothing changes what they insert.
    public static func clean(
        _ transcript: String, dictionary: PersonalDictionary, snippets: SnippetCollection
    ) -> String {
        snippets.expand(in: dictionary.apply(to: clean(transcript)))
    }

    /// Applies the fixed rules only.
    ///
    /// - Parameter shapesSentences: false for code, where capitals and marks are
    ///   not ours to change.
    public static func clean(_ transcript: String, shapesSentences: Bool = true) -> String {
        // In "ls ?" the mark is an argument of its own.
        let split = splitIntoWords(transcript)
        let words = shapesSentences ? repairPunctuation(in: split) : split
        var cleaned = removeHesitations(from: words)

        // If the person only said "um", keep it. Returning nothing would throw
        // away the whole dictation and look like a failure, and "never lose
        // words" outranks tidiness. Only silence (empty input) returns nothing.
        guard cleaned.contains(where: \.hasLetterOrNumber) else { return join(words) }

        if shapesSentences {
            capitaliseSentences(in: &cleaned)
            addFinalFullStop(to: &cleaned)
        }
        return join(cleaned)
    }

    // MARK: - Spacing

    /// Splits at whitespace. Line breaks are remembered; other spacing is not,
    /// which is what later turns every run of spaces into a single space.
    private static func splitIntoWords(_ text: String) -> [Word] {
        var words: [Word] = []
        var current = ""
        var lineBreaks = ""

        for character in text {
            if !character.isWhitespace {
                current.append(character)
                continue
            }
            if !current.isEmpty {
                words.append(Word(text: current, lineBreaksBefore: lineBreaks))
                current = ""
                lineBreaks = ""
            }
            // Line breaks before the first word are just surrounding space.
            if character.isNewline, !words.isEmpty { lineBreaks.append(character) }
        }
        if !current.isEmpty {
            words.append(Word(text: current, lineBreaksBefore: lineBreaks))
        }
        return words
    }

    private static func join(_ words: [Word]) -> String {
        var result = ""
        for word in words {
            if !result.isEmpty {
                result += word.startsLine ? word.lineBreaksBefore : " "
            }
            result += word.text
        }
        return result
    }

    // MARK: - Punctuation

    /// Joins stray marks to the word before them ("hello , there") and reduces
    /// accidental doubles ("hello,, there").
    ///
    /// A stray full stop stays where it is, because it can be meaningful:
    /// "git add ." is not the same as "git add.".
    private static func repairPunctuation(in words: [Word]) -> [Word] {
        var result: [Word] = []
        for word in words {
            if [",", "?", "!"].contains(word.text), !word.startsLine,
                let previous = result.last, previous.hasLetterOrNumber
            {
                result[result.count - 1].text += word.text
            } else {
                result.append(word)
            }
        }
        for index in result.indices {
            result[index].reduceDoubledPunctuation()
        }
        return result
    }

    // MARK: - Hesitations

    private static func removeHesitations(from words: [Word]) -> [Word] {
        var kept: [Word] = []
        var justRemoved = false
        var capitaliseNext = false
        var pendingLineBreaks = ""

        for (index, original) in words.enumerated() {
            var word = original
            if kept.isEmpty {
                word.lineBreaksBefore = ""
            } else if !word.startsLine {
                word.lineBreaksBefore = pendingLineBreaks
            }

            if let hesitation = Hesitation(word),
                !mayCarryMeaning(
                    hesitation, at: index, in: words, after: kept, startsLine: word.startsLine)
            {
                if !word.startsLine, !kept.isEmpty {
                    kept[kept.count - 1].absorb(
                        hesitation.mark,
                        before: index + 1 < words.count ? words[index + 1] : nil)
                }
                justRemoved = true
                capitaliseNext = capitaliseNext || hesitation.isCapitalised
                pendingLineBreaks = word.lineBreaksBefore
                continue
            }

            // "I think — um — yes" must not become "I think — — yes", and
            // "Um — yes" must not start with a dash.
            let isLeftoverDash =
                justRemoved && word.isDash && (kept.last?.isDash ?? true)
            let isLeadingComma = kept.isEmpty && word.text == ","
            if isLeftoverDash || isLeadingComma { continue }

            // "Um, we left" passes its capital letter on: "We left".
            if capitaliseNext { word.capitalise() }
            kept.append(word)
            justRemoved = false
            capitaliseNext = false
            pendingLineBreaks = ""
        }
        return kept
    }

    /// True when something that looks like a hesitation might be a real word.
    private static func mayCarryMeaning(
        _ hesitation: Hesitation, at index: Int, in words: [Word], after kept: [Word],
        startsLine: Bool
    ) -> Bool {
        let previous = kept.last
        let next = index + 1 < words.count ? words[index + 1] : nil

        // "uh huh" (yes), "uh uh" (no), "uh oh" and "um hmm" are answers.
        if hesitation.mark.isEmpty, let next,
            Vocabulary.answers[hesitation.sound]?.contains(next.stem.lowercased()) == true
        {
            return true
        }
        if hesitation.sound == "uh", previous?.text.lowercased() == "uh" { return true }

        // "a 5 um filter": micrometres.
        if hesitation.sound == "um", previous?.text.last?.isNumber == true { return true }

        // Talking about the word itself: "stop saying um", "remove um and uh".
        if let previous, Vocabulary.introducesAWord.contains(previous.text.lowercased()) {
            return true
        }
        if hesitation.mark.isEmpty, let next, next.isJoiner, index + 2 < words.count,
            Hesitation(words[index + 2]) != nil
        {
            return true
        }
        if let previous, previous.isJoiner, kept.count >= 2,
            Hesitation(kept[kept.count - 2])?.mark.isEmpty == true
        {
            return true
        }

        let startsSentence = startsLine || (previous?.mayEndSentence ?? true)
        // "Uh?" on its own is a question, not a pause.
        if startsSentence, ["?", "!"].contains(hesitation.mark) { return true }
        // A capital in mid-sentence suggests a name, such as "Mr. Um".
        return hesitation.isCapitalised && !startsSentence
    }

    // MARK: - Sentences

    private static func capitaliseSentences(in words: inout [Word]) {
        for index in words.indices
        where index == 0 || words[index - 1].clearlyEndsSentence {
            words[index].capitalise()
        }
    }

    /// Adds a full stop only when earlier punctuation shows this is prose and the
    /// last sentence looks like a complete statement. A lone phrase may be a
    /// search term, title or chat reply, where a full stop would be wrong.
    private static func addFinalFullStop(to words: inout [Word]) {
        guard !words.contains(where: \.startsLine),
            let previousEnd = words.dropLast().lastIndex(where: \.clearlyEndsSentence)
        else { return }

        let sentence = words[(previousEnd + 1)...]
        let minimumWords = 4
        guard sentence.count >= minimumWords,
            sentence.allSatisfy({ $0.isDash || $0.stem.isPlainWord }),
            let last = sentence.last, last.text.last?.isLetter == true,
            !Vocabulary.unfinishedEndings.contains(last.text.lowercased()),
            !Vocabulary.questionEndings.contains(last.text.lowercased())
        else { return }

        // "And what time is it" is a question even without its question mark.
        let opening = sentence.lazy
            .map { $0.stem.lowercased() }
            .first { !Vocabulary.sentenceLeadIns.contains($0) }
        if let opening, Vocabulary.questionOpenings.contains(opening) { return }

        words[words.count - 1].text += "."
    }
}
