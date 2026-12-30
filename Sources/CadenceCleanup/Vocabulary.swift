/// The fixed word lists behind the cleanup rules, all in lowercase.
enum Vocabulary {
    /// Two-word answers that begin like a hesitation.
    static let answers: [String: Set<String>] = [
        "uh": ["huh", "uh", "oh"],
        "um": ["hum", "hm", "hmm"],
    ]

    /// Words after which "um" is probably being talked about.
    static let introducesAWord: Set<String> = [
        "say", "says", "saying", "said", "word", "words",
    ]

    /// Words that are practically never followed by an intended comma.
    static let neverBeforeComma: Set<String> = [
        "i", "we", "he", "she", "they", "a", "an", "the",
        "my", "your", "our", "their", "and", "but", "or", "if", "because",
    ]

    /// A sentence ending in one of these was probably cut off.
    static let unfinishedEndings: Set<String> = neverBeforeComma.union([
        "to", "of", "for", "with", "from", "at", "in", "on", "by", "as", "than",
        "that", "so", "is", "are", "was", "were",
    ])

    static let questionEndings: Set<String> = ["right", "huh", "okay", "ok", "yeah", "eh"]

    /// Words that can come before the real start of a question.
    static let sentenceLeadIns: Set<String> = [
        "and", "but", "so", "or", "well", "okay", "ok", "then", "also",
    ]

    static let questionOpenings: Set<String> = [
        "who", "who's", "whose", "what", "what's", "when", "when's", "where", "where's",
        "why", "why's", "how", "how's", "which",
        "am", "is", "are", "was", "were", "do", "does", "did", "have", "has", "had",
        "can", "could", "will", "would", "shall", "should", "may", "might", "must",
        "isn't", "aren't", "wasn't", "weren't", "don't", "doesn't", "didn't",
        "haven't", "hasn't", "hadn't", "can't", "couldn't", "won't", "wouldn't", "shouldn't",
    ]

    /// Abbreviations whose full stop does not end a sentence. Dotted ones such
    /// as "e.g." need no entry: their inner stop already marks them as uncertain.
    static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "etc", "approx",
        "dept", "est", "inc", "ltd", "corp", "vol", "gen", "sgt", "capt", "lt", "rev",
        "ave", "blvd", "rd", "ft", "min", "sec", "hr", "hrs", "oz", "lb", "lbs",
        "jan", "feb", "apr", "aug", "sept", "sep", "oct", "nov", "dec",
    ]
}
