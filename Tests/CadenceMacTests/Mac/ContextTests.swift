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
