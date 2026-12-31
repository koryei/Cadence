import Foundation
import Testing

@testable import CadenceMac

struct ContextTests {
    /// The dictation key may wait at most 2 ms for this.
    @Test func startingToReadTheScreenIsQuick() {
        let reader = ScreenReader()
        let times = (0..<50).map { _ in ContinuousClock().measure { _ = reader.begin() } }.sorted()
        #expect(times[times.count / 2] < .milliseconds(2), "slowest: \(times.last!)")
    }

    /// Without an answer about Contacts this must neither ask nor fail.
    @Test func namesLoadWithoutContacts() throws {
        let words = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../packaging/known-words.txt").standardizedFileURL
        _ = try PeopleNames.load(knownWords: words)
        #expect(!NSFullUserName().isEmpty)
    }

    /// If this fails, everyday words could be learned as names.
    @MainActor
    @Test func theMacKnowsEverydayWords() {
        for word in ["there", "Shop", "running", "website"] {
            #expect(Spelling.kind(of: word) == .everyday, "\(word)")
        }
        #expect(Spelling.kind(of: "Paris") == .name)
        for word in ["koriey", "Koryei", "coriene", "corié"] {
            #expect(Spelling.kind(of: word) == .unknown, "\(word)")
        }
    }
}
