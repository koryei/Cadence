/// The fixed word lists behind the formatting rules, all in lowercase.
///
/// These overlap with the lists in `CadenceCleanup` on purpose. The two modules
/// answer different questions and are kept apart so that either can be changed,
/// reordered or removed without touching the other while the seam between them
/// is still being decided.
enum FormatterVocabulary {
    /// Abbreviations whose full stop does not end a sentence.
    static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "etc", "approx",
        "dept", "est", "inc", "ltd", "corp", "vol", "fig", "figs", "no", "min",
        "sec", "hr", "oz", "lb", "lbs", "jan", "feb", "mar", "apr", "jun", "jul",
        "aug", "sep", "sept", "oct", "nov", "dec",
    ]

    /// Words that are never someone's name or a brand, so a capital on one of
    /// them after a line break can only have come from the pause that made the
    /// break. A capital on anything else is kept, because guessing wrong would
    /// damage a name.
    ///
    /// "I" is deliberately absent: a lowercase "i" is never right.
    static let neverNames: Set<String> = [
        "a", "an", "the", "and", "but", "or", "so", "if", "because", "as", "at",
        "by", "for", "from", "in", "of", "on", "to", "with", "without", "after",
        "before", "when", "while", "that", "this", "these", "those", "there",
        "then", "it", "its", "it's", "we", "our", "you", "your", "they", "them",
        "their", "he", "she", "his", "her", "not", "also", "just", "please",
        "thanks", "thank", "no", "yes", "now", "still", "only", "anyway",
        "however", "finally", "next", "first", "second", "both", "each", "every",
    ]

    /// More words that often open a message and are no names.
    static let casualOpenings: Set<String> = [
        "okay", "ok", "sorry", "well", "yeah", "yep", "sure", "maybe", "hey", "hi", "hello",
        "what", "where", "who", "how", "why", "can", "could", "are", "is", "do", "did",
        "sounds", "see", "let's", "let", "got", "good", "great", "nice", "here", "on",
    ]

    /// Words that begin a noun phrase. A correction that repeats one of these is
    /// restating the whole phrase, not just its last word.
    private static let determiners: Set<String> = [
        "the", "a", "an", "my", "your", "his", "her", "its", "our", "their",
        "this", "that", "these", "those",
    ]

    static func isDeterminer(_ key: String) -> Bool { determiners.contains(key) }

    /// Words a sentence does not end on, because it was probably cut off.
    static let unfinishedEndings: Set<String> = [
        "a", "an", "the", "and", "but", "or", "if", "because", "as", "at", "by",
        "for", "from", "in", "of", "on", "to", "with", "without", "is", "are",
        "was", "were", "be", "been", "am", "my", "your", "our", "their", "his",
        "her", "its", "than", "that", "so", "then", "when", "while", "very",
    ]

    /// Endings that make a sentence a question or a tag, which a full stop
    /// would change.
    static let questionEndings: Set<String> = ["right", "huh", "okay", "ok", "yeah", "eh"]

    /// Words that can come before the real start of a question.
    static let sentenceLeadIns: Set<String> = [
        "and", "but", "so", "or", "well", "okay", "ok", "then", "also",
    ]

    static let questionOpenings: Set<String> = [
        "who", "who's", "whose", "what", "what's", "when", "when's", "where",
        "where's", "why", "why's", "how", "how's", "which",
        "am", "is", "are", "was", "were", "do", "does", "did", "have", "has",
        "had", "can", "could", "will", "would", "shall", "should", "may",
        "might", "must", "isn't", "aren't", "wasn't", "weren't", "don't",
        "doesn't", "didn't", "haven't", "hasn't", "hadn't", "can't", "couldn't",
        "won't", "wouldn't", "shouldn't",
    ]

    /// Words that can come right after "May third" when it is a date.
    static let followsADate: Set<String> = [
        "at", "is", "was", "works", "would", "will", "for", "through", "to", "and", "or",
        "from", "in", "on",
    ]

    /// Small words that people trip over. Leaves out the ones that can rightly
    /// stand twice in a row: "had had", "that that", "what it is is", "log in in".
    /// Words that people repeat on purpose, several times over.
    static let emphaticWords: Set<String> = [
        "no", "yes", "yeah", "yep", "nope", "okay", "ok", "very", "really", "so", "many",
        "far", "more", "never", "go", "wait", "stop", "bye", "knock", "ha", "haha", "ho",
        "hey", "blah", "la", "na",
    ]

    static let stutters: Set<String> = [
        "the", "a", "an", "i", "i'm", "we", "you", "he", "she", "they", "it's", "my",
        "your", "our", "their", "this", "to", "of", "for", "with", "if", "but",
    ]
}
