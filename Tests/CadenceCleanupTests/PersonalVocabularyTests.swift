import CadenceCleanup
import Foundation
import Testing

private func makeDictionary() throws -> PersonalDictionary {
    try PersonalDictionary([
        DictionaryEntry(written: "Koryei", heardAs: ["corey eye", "Koryei"]),
        DictionaryEntry(written: "Corey"),
        DictionaryEntry(written: "adidas"),
        DictionaryEntry(written: "Don"),
        DictionaryEntry(written: "C++", heardAs: ["see plus plus"]),
        DictionaryEntry(written: ".NET", heardAs: ["dot net"]),
        DictionaryEntry(written: "Yahoo!"),
        DictionaryEntry(written: "New York"),
        DictionaryEntry(written: "NYT", heardAs: ["new york times"]),
        DictionaryEntry(written: "D-"),
        DictionaryEntry(written: "US"),
        DictionaryEntry(written: "API"),
        DictionaryEntry(written: "IT", heardAs: ["eye tea"]),
    ])
}

private let address = "1 High St,,  um\n\ncorey eye. my sign off\n"

private func makeSnippets() throws -> SnippetCollection {
    try SnippetCollection([
        Snippet(trigger: "my address", expansion: address),
        Snippet(trigger: "my sign off", expansion: "Best,\nSam"),
        Snippet(trigger: "Koryei link", expansion: "https://example.com"),
    ])
}

private let dictionaryExamples = [
    Example("I met corey eye today.", "I met Koryei today."),
    Example("Is it (Corey-Eye's), or COREY EYE’S?", "Is it (Koryei's), or Koryei’S?"),
    Example("Ask corey, um, then koryei.", "Ask Corey, then Koryei."),
    // The chosen spelling wins over the capital that starts a sentence.
    Example("Um, adidas called.", "adidas called."),
    Example("I know see plus plus and dot net.", "I know C++ and .NET."),
    // The name's own mark is not doubled.
    Example("I use yahoo! Do you use yahoo?", "I use Yahoo! Do you use Yahoo!?"),
    Example("In new york I read the new york times.", "In New York I read the NYT."),
    // An acronym must not take over the everyday word it looks like.
    Example("Tell us about the US api. It is an eye tea job.", "Tell us about the US API. It is an IT job."),
    // Parts of words, separate phrases, addresses and similar terms.
    Example(unchanged: "We don't score. An eye. See C, d or example.net."),
    Example(unchanged: "Mail sam@koryei.com or open notes/koryei.txt today."),
    Example("The corey, eye test.", "The Corey, eye test."),
]

private let snippetExamples = [
    Example("my address", address),
    Example("Um, my address.", address),
    Example("My address?", address),
    Example("Thanks for coming. My sign-off.", "Thanks for coming. Best,\nSam"),
    Example("Here it is.\nmy sign off\nBye.", "Here it is.\nBest,\nSam\nBye."),
    Example("It is here. My address. Bye.", "It is here. \(address) Bye."),
    // A trigger may contain a dictionary word.
    Example("corey eye link", "https://example.com"),
    // Ordinary speech that happens to contain the words.
    Example(unchanged: "My address is new."),
    Example(unchanged: "Send it to my address."),
    Example(unchanged: "Bring my keys, my address, and my bag."),
    Example(unchanged: "It moved. My address? It changed."),
    Example(unchanged: "What did you forget? My address. It changed."),
]

@Test("Applies the dictionary and snippets", arguments: dictionaryExamples + snippetExamples)
func personalises(_ example: Example) throws {
    let result = try TranscriptCleaner.clean(
        example.input, dictionary: makeDictionary(), snippets: makeSnippets())
    #expect(result == example.expected)
}

@Test("Refuses empty and duplicate entries")
func refusesBadEntries() throws {
    #expect(throws: VocabularyError.emptySpelling) { try DictionaryEntry(written: " \n") }
    #expect(throws: VocabularyError.emptyHeardForm(written: "Sam")) {
        try DictionaryEntry(written: "Sam", heardAs: ["..."])
    }
    #expect(throws: VocabularyError.duplicateDictionaryForm("sam", "Sam", "Samuel")) {
        try PersonalDictionary([
            DictionaryEntry(written: "Sam"), DictionaryEntry(written: "Samuel", heardAs: ["sam"]),
        ])
    }
    #expect(throws: VocabularyError.emptyTrigger) { try Snippet(trigger: "", expansion: "x") }
    #expect(throws: VocabularyError.emptyExpansion(trigger: "sig")) {
        try Snippet(trigger: "sig", expansion: "\n")
    }
    #expect(throws: VocabularyError.duplicateTrigger("Sign-off.")) {
        try SnippetCollection([
            Snippet(trigger: "sign off", expansion: "x"),
            Snippet(trigger: "Sign-off.", expansion: "y"),
        ])
    }
}

/// The app stores these, so saved data must come back intact, and a damaged or
/// hand-edited file must not get past the checks.
@Test("Survives saving, and checks what it loads")
func savesAndLoads() throws {
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    let dictionary = try makeDictionary()
    let snippets = try makeSnippets()
    #expect(
        try decoder.decode(PersonalDictionary.self, from: encoder.encode(dictionary)) == dictionary)
    #expect(try decoder.decode(SnippetCollection.self, from: encoder.encode(snippets)) == snippets)

    #expect(throws: VocabularyError.self) {
        try decoder.decode(
            PersonalDictionary.self, from: Data(#"[{"written":"Sam"},{"written":"sam"}]"#.utf8))
    }
    #expect(throws: VocabularyError.self) {
        try decoder.decode(Snippet.self, from: Data(#"{"trigger":"sig","expansion":""}"#.utf8))
    }
}
