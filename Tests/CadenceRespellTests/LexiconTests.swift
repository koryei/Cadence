import Foundation
import Testing

@testable import CadenceRespell

private let bundled = try! Lexicon.bundled()

private enum LexiconTests {
    /// The data file in the source tree, so that a test can check the file the
    /// app is built with rather than a copy of it.
    static let dataFile = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Sources/CadenceRespell/Resources/proper-nouns.txt")
}

@Test("The list that ships is read whole")
func readsTheShippedList() {
    #expect(bundled.entries.count >= 90, "\(bundled.entries.count) entries")
    #expect(bundled.maximumWords >= 2, "a two-word name needs two words of room")
    // Every entry in the data file becomes an entry here, so the count is the
    // count of the file and cannot drift from it without a line being lost.
    let text = try! String(contentsOf: LexiconTests.dataFile, encoding: .utf8)
    let dataLines = text.split(whereSeparator: \.isNewline)
        .filter { !$0.hasPrefix("#") && !$0.allSatisfy(\.isWhitespace) }
    #expect(bundled.entries.count == dataLines.count)
}

@Test("Everyday words need context, and the most common ones are left out")
func marksOrdinaryWordsAsNeedingContext() {
    for word in ["Will", "Mark", "Grace"] {
        #expect(!bundled.entries.contains { $0.spelling == word }, "\(word) is in the list")
    }
    for word in ["Swift", "React", "Cursor", "Slack"] {
        let entry = bundled.entries.first { $0.spelling == word }
        #expect(entry != nil, "\(word) is missing")
        #expect(entry?.needsContext == true, "\(word) does not need context")
    }
}

@Test("The list is well formed")
func keepsTheListWellFormed() throws {
    var spellings: Set<String> = []
    for entry in bundled.entries {
        // Two ways of writing one name would mean the winner is whichever was
        // built last, which is not something to leave to chance.
        #expect(spellings.insert(entry.spelling).inserted, "\(entry.spelling) appears twice")
        #expect(entry.spelling.contains { $0.isLetter }, "\(entry.spelling) has no letters")
        #expect(
            entry.spelling.filter { $0.isLetter || $0.isNumber }.count >= 3,
            "\(entry.spelling) is too short to be told apart")
        for word in entry.contextWords {
            // Context words are compared with the bare letters of a word in the
            // text, so a capital or a space here would never match.
            #expect(word == word.lowercased(), "\(entry.spelling): \(word) is not lower case")
            #expect(
                word.allSatisfy { $0.isLetter }, "\(entry.spelling): \(word) is not one word")
            #expect(
                !FunctionWords.all.contains(word) || entry.needsContext,
                "\(entry.spelling): \(word) is a function word")
        }
    }
}

@Test("A name that sounds like English needs context")
func keepsOrdinaryWordsSafe() {
    // The names the guard exists for, each of which is an everyday word.
    let ordinary = ["swift", "slack", "linear", "cursor", "llama", "copilot"]
    for word in ordinary where bundled.entries.contains(where: { $0.spelling.lowercased() == word }) {
        let entry = bundled.entries.first { $0.spelling.lowercased() == word }!
        #expect(entry.needsContext, "\(entry.spelling)")
    }
    // And a few whose sound is not English at all, which may fire on sound.
    for word in ["Tailscale", "Kubernetes", "Postgres", "Anthropic"] {
        let entry = bundled.entries.first { $0.spelling == word }
        #expect(entry?.needsContext == false, "\(word)")
    }
}

@Test("The file is read by columns, with notes and blank lines skipped")
func readsColumns() throws {
    let text = """
        # a note
        GitHub\tgit hub\tcommit,repo

        Tailscale

        Mark\t\tmr,hi
        """
    let lexicon = try Lexicon(text: text)
    #expect(lexicon.entries.count == 3)
    #expect(lexicon.entries[0] == LexiconEntry(spelling: "GitHub", heardAs: ["git hub"], contextWords: ["commit", "repo"]))
    #expect(lexicon.entries[1] == LexiconEntry(spelling: "Tailscale"))
    #expect(lexicon.entries[2].contextWords == ["mr", "hi"])
    #expect(lexicon.maximumWords == 2)
}

@Test("A broken line stops the load instead of quietly losing a name")
func refusesBrokenLines() {
    #expect(throws: LexiconError.lineWithoutSpelling(1)) {
        try Lexicon(text: "\tgit hub\tcommit")
    }
    #expect(throws: LexiconError.formWithoutLetters("...")) {
        try Lexicon(text: "GitHub\t...\tcommit")
    }
    #expect(throws: LexiconError.noEntries) {
        try Lexicon(text: "# only a note\n")
    }
    #expect(throws: LexiconError.noEntries) {
        try Lexicon(entries: [])
    }
}

@Test("Every spelling answers to its keys before any text is read")
func precomputesEveryKey() throws {
    let lexicon = try Lexicon(entries: [
        LexiconEntry(spelling: "GitHub"),
        LexiconEntry(spelling: "Tailscale"),
        LexiconEntry(spelling: "Mark"),
    ])
    // Looked up by sound, not by walking the list: a mistaken key finds nothing.
    // A name with two pronunciations is found twice, once under each key.
    func spellings(_ text: String) -> Set<String> {
        Set(lexicon.sightings(of: text).map { lexicon.entries[$0.entry].spelling })
    }
    #expect(spellings("git hub") == ["GitHub"])
    #expect(spellings("tale scale") == ["Tailscale"])
    #expect(spellings("kafka").isEmpty)
}
