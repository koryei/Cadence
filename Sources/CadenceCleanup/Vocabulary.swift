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

    /// Words that lead straight into what follows, unless a new clause starts:
    /// "They were, um, good", but "Where they were, um, we saw nothing".
    static let rarelyBeforeComma: Set<String> = [
        "is", "are", "was", "were", "to", "of", "for", "with", "from", "at",
    ]

    /// These often finish a phrase of their own, as in "Hold on, um, let me
    /// check" and "Come in, um, sit down", so they need more evidence.
    static let sometimesBeforeComma: Set<String> = ["in", "on"]

    /// Words that show "in" or "on" has not finished: "in, um, the garden".
    static let determiners: Set<String> = [
        "a", "an", "the", "my", "your", "his", "her", "our", "their",
    ]

    /// Words that begin a new clause, so a comma before them may be intended.
    static let clauseOpenings: Set<String> = [
        "i", "we", "he", "she", "they", "it's", "that's", "there's",
    ]

    /// A sentence ending in one of these was probably cut off.
    static let unfinishedEndings: Set<String> =
        neverBeforeComma
        .union(rarelyBeforeComma)
        .union(sometimesBeforeComma)
        .union(["by", "as", "than", "that", "so"])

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

    /// Everyday words that are also written in capitals as acronyms, such as US,
    /// IT and WHO.
    static let wordsSharedWithAcronyms: Set<String> = [
        "act", "add", "aid", "aids", "all", "am", "an", "arm", "as", "at", "be", "can",
        "do", "for", "go", "he", "hip", "if", "in", "is", "it", "led", "mad", "may",
        "me", "my", "no", "of", "on", "or", "pan", "pin", "ram", "rest", "rip", "sad",
        "so", "soap", "to", "up", "us", "we", "who",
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
