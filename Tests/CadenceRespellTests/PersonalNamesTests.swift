import Foundation
import Testing

@testable import CadenceRespell

/// The real list, as it is packed into the app.
private let known = try! KnownWords(
    contentsOf: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("packaging/known-words.txt"))

private let names = PersonalNames(
    own: ["Aarav Koryei"],
    others: ["Chidi Okafor", "Lucía Moreno", "Kiara Lee", "Will Rose", "Prisha", "ACME", "mom"],
    known: known)

struct PersonalNamesTests {
    @Test(arguments: [
        ("I said coriene.", "I said Koryei."), ("Ask corié's team.", "Ask Koryei's team."),
        ("Koryeh is here.", "Koryei is here."), ("I am Arav, hi.", "I am Aarav, hi."),
        ("koryei", "Koryei"),
        // These three are what Whisper really wrote on the Voice Arena clips.
        ("Mr. Okafar called.", "Mr. Okafor called."), ("Tell Okahor.", "Tell Okafor."),
        ("Call Mureno.", "Call Moreno."),
    ])
    func misheardNamesAreRightTheFirstTime(heard: String, expected: String) {
        #expect(names.respell(heard) == expected)
        #expect(names.respell(expected) == expected)
    }

    /// Words, and real names of other people, however close they are.
    @Test(arguments: [
        "Corey, Cory, Corinne and Corie met Kiera.", "Korea has a core and a curry.",
        "Will you rose early?", "The marine and the kimono.", "Mom and acme.", "KORIE is a code.",
        "Ciaran, Priya and Aditya.", "A caria is not in reach.",
    ])
    func wordsAndOtherRealNamesStay(_ text: String) {
        #expect(names.respell(text) == text)
    }

    /// The limits, written down so that nobody assumes more.
    @Test(arguments: [
        // Real words and names again, so the name stays wrong.
        "I said Corey A.", "Ask Kory.", "Ask Korea.",
        // Another first sound, and too far away.
        "I said Goriel.", "I said Coriander's.",
    ])
    func someManglingsGetThrough(_ text: String) {
        #expect(names.respell(text) == text)
    }

    /// Why the phonetic key alone cannot do this.
    @Test func theSoundKeyIsTooCoarseForShortNames() {
        let key = DoubleMetaphone.key(of: "Koryei")
        #expect(key == DoubleMetaphone.key(of: "core"))
        #expect(key != DoubleMetaphone.key(of: "coriene"))
    }

    @Test func aContactIsNeverGuessedBetweenTwo() {
        let two = PersonalNames(own: [], others: ["Zoryan", "Zoryen"], known: known)
        #expect(two.respell("Ask Zoryin.") == "Ask Zoryin.")
        // An own name may be further away than a contact's.
        let contact = PersonalNames(own: [], others: ["Koryei"], known: known)
        #expect(contact.respell("coriene and corié") == "coriene and Koryei")
        #expect(names.respell("Ask corié.", keeping: ["corié"]) == "Ask corié.")
    }

    @Test func theListIsSortedAndComplete() {
        for word in ["aarav", "zoo", "meetings", "corinne", "okafor", "Renée", "the"] {
            #expect(known.contains(word), "\(word)")
        }
        for word in ["coriene", "corié", "koryei", "", "aaaa", "zzzzz"] {
            #expect(!known.contains(word), "\(word)")
        }
    }
}
