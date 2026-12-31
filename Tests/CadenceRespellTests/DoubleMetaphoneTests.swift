@testable import CadenceRespell
import Testing

private func key(_ word: String) -> PhoneticKey { DoubleMetaphone.key(of: word) }

/// Whether two spellings could be the same word heard two ways: any key of one
/// equals any key of the other.
private func soundAlike(_ one: String, _ other: String) -> Bool {
    !Set(key(one).values).isDisjoint(with: Set(key(other).values))
}

private func XCTAssertSoundAlike(_ one: String, _ other: String) {
    #expect(soundAlike(one, other), "\"\(one)\" \(key(one)) and \"\(other)\" \(key(other))")
}

@Test("A word heard two ways gives one key")
func collapsesSpellingsOfOneSound() {
    // The two cases named in the request for this work.
    XCTAssertSoundAlike("clawed", "Claude")
    XCTAssertSoundAlike("tale", "tail")
    XCTAssertSoundAlike("tale scale", "tailscale")
    XCTAssertSoundAlike("clawed code", "claudecode")

    XCTAssertSoundAlike("smith", "smythe")
    XCTAssertSoundAlike("figma", "phycma")
    XCTAssertSoundAlike("notion", "noshan")
    XCTAssertSoundAlike("kubernetes", "kubernetties")
    XCTAssertSoundAlike("cursor", "curser")
    XCTAssertSoundAlike("anthropic", "anthropik")
}

@Test("A name and its second pronunciation are found from either side")
func findsThroughTheSecondPronunciation() {
    // "Schmidt" is "XMT" as a German name and "SMT" in English. "Smith" is
    // "SM0", and "XMT" as its rarer pronunciation. The two are the same name
    // only if both keys are compared.
    #expect(key("schmidt").primary == "XMT")
    #expect(key("smith").secondary == "XMT")
    XCTAssertSoundAlike("smith", "schmidt")
}

@Test("Keys ignore case, digits, marks and spaces")
func ignoresEverythingThatIsNotALetter() {
    #expect(key("GitHub") == key("github"))
    #expect(key("Git-Hub") == key("git hub"))
    #expect(key("GitHub,") == key("github"))
    #expect(key("Node.js").primary == key("nodejs").primary)
    #expect(key("GPT-4").primary == key("gpt").primary)
}

@Test("A word with no letters has no key")
func emptyForWordsWithoutLetters() {
    #expect(key("").isEmpty)
    #expect(key("1234").isEmpty)
    #expect(key("--").isEmpty)
    #expect(key("a").primary == "A")
}

@Test("Silent openings are skipped")
func skipsSilentLetters() {
    XCTAssertSoundAlike("knight", "night")
    XCTAssertSoundAlike("write", "rite")
    XCTAssertSoundAlike("psalm", "salm")
    XCTAssertSoundAlike("gnome", "nome")
}

@Test("Different words keep different keys")
func keepsUnrelatedWordsApart() {
    #expect(!soundAlike("kubernetes", "docker"))
    #expect(!soundAlike("postgres", "grafana"))
    #expect(!soundAlike("github", "gitlab"))
    #expect(!soundAlike("swift", "svelte"))
    #expect(!soundAlike("chrome", "firefox"))
}

/// The collisions this scheme is known to produce, written down so that the
/// guard rules can be judged against them rather than against a hope.
@Test("Known collisions of the scheme")
func documentsKnownCollisions() {
    // Places and everyday words. "settle" and "Seattle" are the case that cost
    // the place-name rule its shortcut: they are the same six sounds.
    #expect(key("settle").primary == key("seattle").primary)
    #expect(key("reads").primary == key("redis").primary)
    #expect(key("reads").primary == key("red is").primary)
    // Three-letter keys cover a lot of English: "up", "app" and "Whop".
    #expect(key("up").primary == key("app").primary)
    #expect(key("app").primary == key("whop").primary)
    // "cloud" and "clawed" are the same sound, which is why "Claude" is only in
    // the name list inside "Claude Code".
    #expect(key("cloud").primary == key("clawed").primary)
    // A long word can still collide with another long word.
    #expect(key("opened").primary == key("ubuntu").primary)
}
