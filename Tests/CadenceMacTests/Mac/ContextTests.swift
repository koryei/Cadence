import Foundation
import Testing

@testable import CadenceMac

struct ContextTests {
    /// If this fails, everyday words could be learned as names.
    @MainActor
    @Test func theMacKnowsEverydayWords() {
        for word in ["there", "Shop", "running", "website"] {
            #expect(Spelling.kind(of: word) == .everyday, "\(word)")
        }
        #expect(Spelling.kind(of: "Paris") == .name)
        #expect(Spelling.kind(of: "koriey") == .unknown)
    }
}
