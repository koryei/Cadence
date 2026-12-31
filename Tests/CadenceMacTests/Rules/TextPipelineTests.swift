import CadenceCleanup
import CadenceRespell
import Foundation
import Testing

@testable import CadenceMac

struct TextPipelineTests {
    private func tidy(
        _ transcript: String, dictionary: [DictionaryEntry] = [], snippets: [Snippet] = [],
        onScreen: [ScreenTerm] = []
    ) throws -> String {
        try TextPipeline(
            dictionary: PersonalDictionary(dictionary), snippets: SnippetCollection(snippets),
            matcher: NameMatcher()
        ).tidy(transcript, using: onScreen)
    }

    /// Whisper starts a line for every few seconds of speech.
    @Test func onlySpokenLineBreaksStay() throws {
        #expect(
            try tidy("The desk closes early.\nWe went to\nParis. New paragraph. See you\nSoon.")
                == "The desk closes early. We went to Paris.\n\nSee you Soon.")
    }

    @Test func everyStepRuns() throws {
        #expect(
            try tidy("Um, push it to git hub, it costs\nseven thousand, wait no, four thousand dollars.")
                == "Push it to GitHub, it costs $4,000.")
    }

    @Test func thePersonsOwnSpellingsWin() throws {
        let own = [
            try DictionaryEntry(written: "tailscale"),
            try DictionaryEntry(written: "Claudius", heardAs: ["clawed code"]),
        ]
        #expect(
            try tidy("My tale scale and Tailscale notes. I asked clawed code.", dictionary: own)
                == "My tailscale and tailscale notes. I asked Claudius.")
    }

    /// The text says "25" by the time these are looked for.
    @Test func entriesWithNumbersStillWork() throws {
        let room = [try Snippet(trigger: "room twenty five", expansion: "twenty five Main St")]
        #expect(try tidy("Room twenty five.", snippets: room) == "twenty five Main St")
        let band = [try DictionaryEntry(written: "Twenty Two Motors")]
        #expect(
            try tidy("I like twenty two motors a lot.", dictionary: band)
                == "I like Twenty Two Motors a lot.")
    }

    /// Nothing typed in, nothing corrected, nothing saved.
    @Test func namesAreRightTheFirstTimeAndNeverStored() throws {
        let folder = try ScratchFolder()
        let words = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../packaging/known-words.txt").standardizedFileURL
        let store = VocabularyStore(directory: folder.url, matcher: try NameMatcher())
        #expect(store.clean("I said coriene.") == "I said coriene.")

        // Five thousand contacts, which is more than most people have.
        let letters = Array("abdefghiklmnoprstuvyz")
        let many = (0..<5_000).map { number in
            String((0..<7).map { letters[(number * 31 + $0 * number * 7 + $0) % letters.count] })
                .capitalized
        }
        let names = PersonalNames(
            own: ["Koryei"], others: many + ["Okafor"], known: try KnownWords(contentsOf: words))
        store.setNames(names)
        #expect(store.clean("I said coriene to Okafar, not Corey.") == "I said Koryei to Okafor, not Corey.")
        #expect(store.clean("rename coriene to okafar", style: .code) == "rename coriene to okafar")
        #expect(store.clean("Hi Okafar, it works. Thanks, Coriene.", style: .email)
            == "Hi Okafor,\n\nIt works.\n\nThanks,\nKoryei")
        try store.setSnippets([Snippet(trigger: "sign", expansion: "coriene")])
        #expect(store.clean("Sign.") == "coriene")
        for file in try FileManager.default.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: nil) {
            #expect(try !folder.text(file).contains("Okafor"))
        }

        let spoken = "Please tell coriene and Okafar that the budget is late. " + String(repeating: "We will talk about it again soon. ", count: 5)
        let fastest = (0..<100).map { _ in ContinuousClock().measure { _ = names.respell(spoken) } }.min()!
        print("SPEED 5,000 contacts \(fastest)")
        #if !DEBUG
            #expect(fastest < .milliseconds(1))
        #endif
    }

    @Test func aNameOnTheScreenIsEvidenceButAnInstalledAppIsNot() throws {
        func term(_ source: ScreenTerm.Source) -> [ScreenTerm] {
            [ScreenTerm(spelling: "Stripe", source: source, isDistinctive: false)]
        }
        #expect(try tidy("Ask stripe about it.", onScreen: term(.windowTitle)) == "Ask Stripe about it.")
        #expect(try tidy("Ask stripe about it.", onScreen: term(.application)) == "Ask stripe about it.")
    }

    /// Each of these once lost or changed a word.
    @Test(arguments: [
        "There's no wait at the desk.", "I can't wait, no matter what.",
        "He left. Wait, no one told me.", "No, wait, I'll come with you.",
        "It costs a lot, wait no, let me check first.", "I was sorry I meant nothing to her.",
        "Call 5 5 5 1 2 3 4 now.", "New York, New York is great.",
        "It went over and over and over.", "Thanks a million for this.",
        "The liver, colon, and lungs.", "Period, that is final.",
        "The meeting will start soon.", "I told her to mark essays.",
        "Move the cursor in the editor.", "The test flight went well.",
        "Our sales force grew.", "We had a strong tailwind.", "Zoom in on the video.",
        "It opens at 7 a.m. on the 12th.", "The S.A.T. prep course starts soon.",
        "Is it session 2?\nHer name is Zil.", "May third parties use this?", "It takes nine to twelve weeks.",
    ])
    func ordinarySentencesStayAsSaid(_ sentence: String) throws {
        #expect(try tidy(sentence) == sentence.replacing("\n", with: " "))
    }
}
