/// Words that carry no meaning of their own, which no name may be made of.
///
/// A span of nothing but these can sound like a name without being one: "in
/// the" and the given name "Anthea" share the key "AN0". Refusing them costs
/// nothing, because no product or person is called "in the".
///
/// The rule only applies to spans of two words or more, because a single word
/// that is also a function word can still be a name: "Will" is a person, and
/// "will" is a verb. That one decision is made by the name list, which marks
/// such a name as needing context.
enum FunctionWords {
    /// Words that follow a verb but almost never a name: "mark the boxes",
    /// "mark it as done", "mark down the price".
    static let afterAVerb: Set<String> = [
        "a", "an", "the", "this", "that", "these", "those", "it", "them", "him", "her",
        "his", "its", "my", "your", "our", "their", "some", "any", "each", "every", "both",
        "as", "down", "up", "out", "over",
    ]

    /// Words that follow an ordinary verb, as in "zoom in" and "react to".
    static let afterAWord: Set<String> = [
        "in", "into", "on", "to", "at", "when", "if", "as", "down", "up", "out", "over",
    ]

    /// Words that come before a noun or a verb, and seldom right before a brand.
    static let beforeAWord: Set<String> = [
        "a", "an", "the", "this", "that", "these", "those", "some", "any", "no", "my",
        "your", "his", "her", "its", "our", "their", "to", "not", "i", "you", "we",
        "they", "can", "could", "will", "would", "should", "must", "may", "might", "do",
        "does", "did", "don't", "dont", "please", "of", "more", "very",
    ]

    static let all: Set<String> = [
        "a", "an", "the", "and", "or", "but", "nor", "so", "if", "then", "than", "that",
        "this", "these", "those", "there", "here", "of", "to", "in", "on", "at", "by",
        "for", "from", "with", "without", "into", "onto", "over", "under", "about",
        "as", "is", "am", "are", "was", "were", "be", "been", "being", "it", "its",
        "i", "you", "he", "she", "we", "they", "me", "him", "her", "us", "them",
        "my", "your", "his", "our", "their", "not", "no", "yes", "do", "does", "did",
        "have", "has", "had", "will", "would", "can", "could", "should", "may",
        "might", "must", "up", "out", "off", "all", "any", "some", "very", "just",
    ]
}
