import CadenceCleanup
import Foundation
import Testing

@testable import CadenceMac

struct CorrectionTests {
    /// A tiny stand-in for the Mac's dictionary.
    private func kind(_ word: String) -> WordKind {
        let everyday: Set = [
            "their", "there", "shop", "meet", "tail", "scale", "website", "web", "site", "eye",
        ]
        if everyday.contains(word.lowercased()) { return .everyday }
        return ["paris", "corey", "corinne", "caleb"].contains(word.lowercased()) ? .name : .unknown
    }

    private func learned(_ inserted: String, _ edited: String) -> [String] {
        CorrectionRules.corrections(from: inserted, to: edited, kind: kind).map {
            "\($0.heard) > \($0.written)\($0.needsRepeat ? " (twice)" : "")"
        }
    }

    @Test(arguments: [
        ("Ask Koriey about it.", "Ask Koryei about it.", "Koriey > Koryei"),
        ("I like wop's new page.", "I like Whop's new page, a lot.", "wop > Whop"),
        ("Use cooper netties for this.", "Use Kubernetes for this.", "cooper netties > Kubernetes"),
        ("Connect over tail scale now.", "Connect over Tailscale now.", "tail scale > Tailscale"),
        ("Ask corey eye about it.", "Ask Koryei about it.", "corey eye > Koryei"),
        // An unusual name, mangled: little alike on paper, close in sound.
        ("I said coriene today.", "I said Koryei today.", "coriene > Koryei"),
        ("I said corié today.", "I said Koryei today.", "corié > Koryei"),
        ("Coriene.", "Koryei.", "Coriene > Koryei"),
        // A real name may be meant next time, so once is not enough.
        ("Send Paris the notes.", "Send Perris the notes.", "Paris > Perris (twice)"),
    ])
    func misheardNamesAreLearned(inserted: String, edited: String, expected: String) {
        #expect(learned(inserted, edited) == [expected])
    }

    /// Each of these would damage later dictations if it were learned.
    @Test(arguments: [
        ("Put it over there today.", "Put it over their today."),
        ("Go to the wop today.", "Go to the shop today."),
        ("Open the web site now.", "Open the website now."),
        ("Let us meet Zorblat today.", "Let us meet Quimby today."),
        // Changes of mind: one real name for another, in both directions.
        ("Let us meet Corinne today.", "Let us meet Koryei today."),
        ("Let us meet Koryei today.", "Let us meet Corinne today."),
        ("Let us meet Caleb today.", "Let us meet Koryei today."),
        ("Let us meet Mika today.", "Let us meet Nico today."),
        ("Let us meet Carina today.", "Let us meet Kavya today."),
        ("Let us meet Coralie today.", "Let us meet Koryei today."),
        ("Use dotnet for this.", "Use .NET for this."),
        ("Ask Koriey about it.", "Ask Koriey about it. Then call Siobhan."),
        ("Ask Koriey", "Ask Koryei tomorrow morning"),
        ("Mail koriey about it.", "Mail koryei@example.com about it."),
    ])
    func otherEditsAreNot(inserted: String, edited: String) {
        #expect(learned(inserted, edited).isEmpty)
    }

    /// "Whop" is also an English word.
    @Test func aKnownBrandIsLearnedEvenIfItIsAWord() throws {
        let matcher = try NameMatcher()
        func learned(_ inserted: String, _ edited: String) -> [Correction] {
            CorrectionRules.corrections(from: inserted, to: edited, isKnownName: matcher.knows) {
                ["whop", "shop"].contains($0.lowercased()) ? .everyday : .unknown
            }
        }
        let wap = Correction(heard: "WAP", written: "Whop", needsRepeat: false)
        #expect(learned("I sell it on WAP now.", "I sell it on Whop now.") == [wap])
        #expect(learned("I sell it on WAP now.", "I sell it on whop now.").isEmpty)
        #expect(learned("Go to the shop now.", "Go to the Whop now.").isEmpty)
    }

    @Test func anEditThatWasTakenBackDoesNotCount() {
        var watch = CorrectionWatch(inserted: "Ask Zorvax now.")
        for _ in 1...3 { _ = watch.see("Ask Zorvex now.") }
        #expect(watch.settled == "Ask Zorvex now.")
        _ = watch.see("Ask Zorvax now.")
        #expect(watch.settled == nil)

        // Going on with the message is no reason to forget it.
        for _ in 1...3 { _ = watch.see("Ask Zorvex now.") }
        _ = watch.see("Ask Zorvex now. And th")
        #expect(watch.settled == "Ask Zorvex now.")
    }

    @Test func halfTypedWordsAndSentMessagesDoNotCount() {
        var watch = CorrectionWatch(inserted: "Ask Koriey about it.")
        for text in ["Ask Kor about it.", "Ask Korye about it."] {
            let isThere = watch.see(text)
            #expect(isThere)
            #expect(watch.settled == nil)
        }
        for _ in 1...3 { _ = watch.see("Ask Koryei about it.") }
        // Only a name was dictated, so nothing else can show it is still there.
        var name = CorrectionWatch(inserted: "Coriene.")
        for _ in 1...3 { _ = name.see("Koryei.") }
        #expect(name.settled == "Koryei.")

        // The message is sent and the field is empty: the lesson stays.
        let isStillThere = watch.see("")
        #expect(!isStillThere)
        #expect(watch.settled == "Ask Koryei about it.")
    }
}

/// Someone else's text around ours changes as well. None of that is a correction.
struct InsertedSpanTests {
    /// What is found of "Zorvax" after the field changed from `before` to `after`.
    private func found(_ before: String, _ after: String) throws -> String? {
        func reader(_ field: String) -> (Range<Int>) -> String? {
            let units = Array(field.utf16)
            return { $0.upperBound <= units.count ? String(decoding: units[$0], as: UTF16.self) : nil }
        }
        let start = try #require(before.range(of: "Zorvax")).lowerBound.utf16Offset(in: before)
        let span = try #require(
            InsertedSpan("Zorvax", at: start, fieldLength: before.utf16.count, read: reader(before)))
        return span.current(fieldLength: after.utf16.count, read: reader(after))
    }

    @Test func editsOfOurTextAreFound() throws {
        #expect(try found("Hi Zorvax abc", "Hi Zorvex abc") == "Zorvex")
        #expect(try found("Hi Zorvax abc", "Hi Zorvaxia abc") == "Zorvaxia")
        #expect(try found("Hi Zorvax", "Hi Zorvex and more") == "Zorvex and more")
        #expect(try found("Zorvax", "Zorva") == "Zorva")
    }

    @Test(arguments: [
        ("Hi Zorvax abc", "Hi Zorvax ab"), ("Hi Zorvax abc", "Hi Zorvax"),
        ("Hi Zorvax abc", "Hi Zorvax abc and more"),
    ])
    func textAfterOursIsNotOurs(before: String, after: String) throws {
        #expect(try found(before, after) == "Zorvax")
    }

    /// Where ours begins or ends is unclear then, so nothing may be learned.
    @Test(arguments: [
        ("Hello Zorvax abc", "Hell Zorvax abc"), ("Hello Zorvax abc", "Oh, hello Zorvax abc"),
        ("Hello Zorvax abc", "Hello Zorvex ab"), ("Hello Zorvax abc", ""),
    ])
    func unclearPlacesAreLeftAlone(before: String, after: String) throws {
        #expect(try found(before, after) == nil)
    }
}

@MainActor
struct LearningTests {
    private func correction(
        _ heard: String, _ written: String, needsRepeat: Bool = false
    ) -> Correction {
        Correction(heard: heard, written: written, needsRepeat: needsRepeat)
    }

    @Test func aLessonSurvivesARestartAndIsUndoneByCorrectingItBack() throws {
        let folder = try ScratchFolder()
        try VocabularyStore(directory: folder.url).learn(correction("wop", "Whop"))

        let store = VocabularyStore(directory: folder.url)
        #expect(store.clean("Open wop now.") == "Open Whop now.")
        #expect(store.dictionary.entries.map(\.isLearned) == [true])
        try store.learn(correction("Whop", "wop"))
        #expect(store.dictionary.entries.isEmpty)
    }

    @Test func aLearnedBrandReachesTheNextDictation() throws {
        let folder = try ScratchFolder()
        let store = VocabularyStore(directory: folder.url, matcher: try NameMatcher())
        try store.learn(correction("WAP", "Whop"))
        #expect(store.clean("My WAP store is live, and wap's fees are low.")
            == "My Whop store is live, and Whop's fees are low.")
    }

    /// The owner's own example: fixed by hand once, right from then on.
    @Test func aMangledNameIsRightFromThenOn() throws {
        let folder = try ScratchFolder()
        let store = VocabularyStore(directory: folder.url, matcher: try NameMatcher())
        for heard in ["coriene", "corié"] {
            let found = CorrectionRules.corrections(
                from: "I said \(heard) today.", to: "I said Koryei today."
            ) { ["i", "said", "today"].contains($0.lowercased()) ? .everyday : .unknown }
            try store.learn(#require(found.first))
        }
        let nextLaunch = VocabularyStore(directory: folder.url, matcher: try NameMatcher())
        #expect(nextLaunch.clean("Ask Coriene, or Corié's team.") == "Ask Koryei, or Koryei's team.")
        #expect(nextLaunch.dictionary.entries.count == 1)
    }

    @Test func aBetterSpellingReplacesTheLearnedOne() throws {
        let folder = try ScratchFolder()
        let store = VocabularyStore(directory: folder.url)
        try store.learn(correction("Koriey", "Koryey"))
        try store.learn(correction("Koryey", "Koryei"))
        #expect(store.clean("Koriey and Koryey.") == "Koryei and Koryei.")
        #expect(store.dictionary.entries.count == 1)
    }

    @Test func entriesThePersonTypedAreNeverChanged() throws {
        let folder = try ScratchFolder()
        let store = VocabularyStore(directory: folder.url)
        let own = [try DictionaryEntry(written: "Whop", heardAs: ["wop"])]
        try store.setDictionary(own)
        try store.learn(correction("Whop", "Wopp"))
        try store.learn(correction("wopp", "WHOP"))
        #expect(store.dictionary.entries == own)
    }

    @Test func aRealNameHasToBeCorrectedTwice() throws {
        let folder = try ScratchFolder()
        let store = VocabularyStore(directory: folder.url)
        try store.learn(correction("Paris", "Perris", needsRepeat: true))
        #expect(store.clean("Paris.") == "Paris.")
        try store.learn(correction("Paris", "Perris", needsRepeat: true))
        #expect(store.clean("Paris.") == "Perris.")
    }
}
