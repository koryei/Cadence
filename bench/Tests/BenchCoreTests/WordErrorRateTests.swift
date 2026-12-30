import Testing
@testable import BenchCore

@Test func punctuationAndCaseAreNotErrors() {
    let result = WordErrorRate.compare(reference: "WELL DON'T STOP MISTER QUILTER", hypothesis: " Well, don't stop, Mr. Quilter.\n")
    #expect(result == WordErrors(edits: 0, referenceWords: 5))
}

@Test func changedAddedAndMissingWordsEachCountOnce() {
    let reference = "the cat sat on the mat"
    #expect(WordErrorRate.compare(reference: reference, hypothesis: "the cat sat on a mat").edits == 1)
    #expect(WordErrorRate.compare(reference: reference, hypothesis: "the cat sat down on the mat").edits == 1)
    #expect(WordErrorRate.compare(reference: reference, hypothesis: "the cat sat on mat").edits == 1)
}

@Test func anEmptyTranscriptIsCompletelyWrong() {
    #expect(WordErrorRate.compare(reference: "all of this was lost", hypothesis: "").rate == 1)
}

@Test func digitsMatchSpelledOutNumbers() {
    #expect(WordErrorRate.normalisedWords("1,215 men, 40 horses") == ["one", "thousand", "two", "hundred", "fifteen", "men", "forty", "horses"])
}

@Test func hyphensSeparateWords() {
    #expect(WordErrorRate.compare(reference: "a well known man", hypothesis: "A well-known man.").edits == 0)
}
