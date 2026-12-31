import CadenceCleanup
import CadenceFormatting
import CadenceRespell

/// Every step from the engine's transcript to the text at the cursor.
///
/// The order decides who has the last word:
///
/// 1. The engine's line breaks go, because they only show where it paused to work.
/// 2. Hesitations go, before they can get between the words of a number or command.
/// 3. Numbers, corrections and commands are written the way people write them.
/// 4. The personal dictionary, so that nothing above can alter a chosen spelling.
/// 5. Names we know, except where the person's own spelling is already in use.
/// 6. The names of the person and the people they know, except in code.
/// 7. The last touch for the app in front, such as the greeting of an email.
/// 8. Snippets, whose text is inserted exactly as it was saved.
struct TextPipeline: Sendable {
    private let dictionary: PersonalDictionary
    private let snippets: SnippetCollection
    private let spellings: [String]
    private let matcher: (any TermMatcher)?
    private let names: PersonalNames?

    init(
        dictionary: PersonalDictionary = .empty, snippets: SnippetCollection = .empty,
        matcher: (any TermMatcher)? = nil, names: PersonalNames? = nil
    ) {
        spellings = dictionary.entries.map(\.written)
        self.dictionary = Self.withFigures(dictionary)
        self.snippets = Self.withFigures(snippets)
        self.matcher = matcher
        self.names = names
    }

    func tidy(
        _ transcript: String, using terms: [ScreenTerm], style: WritingStyle = .plain,
        startsLowercase: Bool = false
    ) -> String {
        let cleaned = TranscriptCleaner.clean(
            TranscriptFormatter.joinSegments(transcript), shapesSentences: !style.isCode)
        let formatted = dictionary.apply(to: TranscriptFormatter.format(cleaned, style: style))
        let named =
            matcher?.respell(
                formatted, using: terms, keeping: spellings, keepsCase: style.isCode) ?? formatted
        // A name we just recognised may be one the person spells their own way.
        let spelled = named == formatted ? named : dictionary.apply(to: named)
        // In code, a word that no dictionary knows is most likely an identifier.
        let addressed =
            style.isCode ? spelled : names?.respell(spelled, keeping: spellings) ?? spelled
        return snippets.expand(
            in: TranscriptFormatter.finish(
                addressed, style: style, startsLowercase: startsLowercase))
    }

    // MARK: - Entries that contain a number

    // Someone who saved the trigger "room twenty five" says exactly that, but by
    // the time we look for it the text says "room 25". So both forms count.

    private static func withFigures(_ dictionary: PersonalDictionary) -> PersonalDictionary {
        var entries = dictionary.entries
        for (index, entry) in entries.enumerated() {
            let forms = ([entry.written] + entry.heardAs).flatMap(writtenForms)
            guard !forms.isEmpty,
                let extended = try? DictionaryEntry(
                    written: entry.written, heardAs: entry.heardAs + forms)
            else { continue }
            var changed = entries
            changed[index] = extended
            // A form that another entry already claims stays with that entry.
            if (try? PersonalDictionary(changed)) != nil { entries = changed }
        }
        return (try? PersonalDictionary(entries)) ?? dictionary
    }

    private static func withFigures(_ collection: SnippetCollection) -> SnippetCollection {
        var result = collection
        for snippet in collection.snippets {
            for form in writtenForms(of: snippet.trigger) {
                guard let extra = try? Snippet(trigger: form, expansion: snippet.expansion),
                    let extended = try? SnippetCollection(result.snippets + [extra])
                else { continue }
                result = extended
            }
        }
        return result
    }

    /// How the formatter writes a phrase, at the start of a sentence and inside
    /// one. Empty when it contains no number.
    private static func writtenForms(of phrase: String) -> [String] {
        let opening = "so "
        let alone = TranscriptFormatter.format(phrase)
        let inside = String(TranscriptFormatter.format(opening + phrase).dropFirst(opening.count))
        return Set([alone, inside]).filter { form in
            form.contains(where: \.isNumber) && form.lowercased() != phrase.lowercased()
        }
    }
}
