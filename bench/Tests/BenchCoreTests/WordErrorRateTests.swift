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

@Test func aBritishSpellingIsNotAHearingError() {
    // Both ways round, because either side of a dictation may choose the spelling.
    #expect(WordErrorRate.compare(reference: "the favour of colour", hypothesis: "the favor of color").edits == 0)
    #expect(WordErrorRate.compare(reference: "the favor of color", hypothesis: "the favour of colour").edits == 0)
}

@Test func spellingVariantsDoNotHideARealMistake() {
    #expect(WordErrorRate.compare(reference: "a favourite harbour", hypothesis: "a favourite arbour").edits == 1)
}

@Test func theSpellingListIsRead() {
    // A file that silently failed to load would leave every figure slightly
    // different, so its size is checked rather than assumed.
    #expect(WordErrorRate.spellingVariants.count > 1_500)
    #expect(WordErrorRate.spellingVariants["colour"] == "color")
}
