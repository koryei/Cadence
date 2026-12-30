import CadenceCleanup
import Testing

#if DEBUG
    private let isOptimisedBuild = false
#else
    private let isOptimisedBuild = true
#endif

/// Cleanup shares a 500 ms budget with transcription, so it must cost almost
/// nothing. Only the optimised build is timed, because that is what people run.
/// The fastest of several runs is used, so a busy machine is unlikely to fail it.
@Test("Cleans 100 words in under 5 ms", .enabled(if: isOptimisedBuild, "Needs -c release"))
func isFast() throws {
    // Every entry begins like the text, so a one-by-one search would be slow.
    let dictionary = try PersonalDictionary(
        (0..<200).map { try DictionaryEntry(written: "Name\($0)", heardAs: ["we went \($0)"]) })
    let snippets = try SnippetCollection(
        (0..<50).map { try Snippet(trigger: "we went \($0)", expansion: "Text \($0)") })
    let text = String(repeating: "Um, we went home, uh, early and it rained. ", count: 12)

    let clock = ContinuousClock()
    let fastest = (0..<20).map { _ in
        clock.measure {
            _ = TranscriptCleaner.clean(text, dictionary: dictionary, snippets: snippets)
        }
    }.min()!
    #expect(fastest < .milliseconds(5))
}
