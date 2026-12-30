import Foundation
import Testing

@testable import CadenceRespell

private let bundled = Respeller(lexicon: try! Lexicon.bundled())

private func respell(_ text: String, _ context: Respeller.Context = .empty) -> String {
    bundled.respell(text, in: context)
}

// MARK: - What it fixes

@Test("A product name said as ordinary words is written as the product")
func fixesNamesSaidAsOtherWords() {
    // The case the whole module was asked for.
    #expect(respell("clawed code wrote the fix") == "Claude Code wrote the fix")
    #expect(
        respell("I asked clawed code to refactor the repo")
            == "I asked Claude Code to refactor the repo")
    #expect(respell("tale scale is down again") == "Tailscale is down again")
    #expect(respell("we deployed to cooper netties last night") == "we deployed to Kubernetes last night")
    #expect(respell("push it to git hub") == "push it to GitHub")
    #expect(respell("open it in excode") == "open it in Xcode")
    #expect(respell("the sequel lite file is corrupt") == "the SQLite file is corrupt")
    #expect(respell("we use swift ui for the menu") == "we use SwiftUI for the menu")
    #expect(respell("the anthropik api is slow") == "the Anthropic api is slow")
}

@Test("The name keeps the punctuation and the possessive around it")
func keepsSurroundingMarks() {
    #expect(respell("is that git hub?") == "is that GitHub?")
    #expect(respell("\"tale scale\", he said") == "\"Tailscale\", he said")
    #expect(respell("git hub's settings") == "GitHub's settings")
    #expect(respell("tale scale’s dashboard") == "Tailscale’s dashboard")
    #expect(respell("check git hub, then git hub.") == "check GitHub, then GitHub.")
    #expect(respell("  git hub") == "  GitHub")
    #expect(respell("git hub\n\nthen more") == "GitHub\n\nthen more")
    #expect(respell("(git hub)") == "(GitHub)")
}

@Test("A name that needs context is written when the sentence gives it")
func writesNamesThatNeedContext() {
    #expect(respell("hi mark, can you send the report") == "hi Mark, can you send the report")
    #expect(respell("I emailed will about it") == "I emailed Will about it")
    #expect(respell("thanks grace") == "thanks Grace")
    #expect(respell("we met sam at the door") == "we met Sam at the door")
    #expect(respell("the swift compiler is slow") == "the Swift compiler is slow")
    #expect(respell("I wrote a react component") == "I wrote a React component")
    #expect(respell("ask notion about the page") == "ask Notion about the page")
}

@Test("A word from the app or the screen names the thing without help from the sentence")
func usesWhatIsOnScreen() {
    #expect(
        respell("remind mark tomorrow", Respeller.Context(appName: "Mark"))
            == "remind Mark tomorrow")
    #expect(respell("ask mark about it", Respeller.Context(harvested: ["Mark"])) == "ask Mark about it")
    #expect(respell("send it in slack", Respeller.Context(appName: "Slack")) == "send it in Slack")
}

@Test("Text that already says the name is left exactly as it is")
func leavesCorrectTextAlone() {
    for text in [
        "GitHub is down", "GitHub's settings", "Tailscale", "Claude Code wrote it",
        "the Swift compiler is slow", "hi Mark", "macOS 15", "VS Code", "npm install",
    ] {
        #expect(respell(text) == text)
    }
}

@Test("Respelling twice is the same as respelling once")
func isIdempotent() {
    let texts = [
        "clawed code wrote the fix", "tale scale is down", "hi mark", "git hub's settings",
        "the term waste in the language", "TAIL SCALE", "a tale, scale by two",
        "hi mark, can you send the report",
    ]
    for text in texts {
        let once = respell(text)
        #expect(respell(once) == once, Comment(rawValue: once))
    }
}

// MARK: - Each guard, and the proof that it does not fire

/// Checks that the text did not change *and* that a name was found and then
/// refused by the rule named. The second half is the point: a test that only
/// shows nothing changed would pass just as well if the name list had lost the
/// entry, or if the sound had never matched anything.
private func expectHeld(
    _ text: String, by reason: ContextGuard.Refusal, _ context: Respeller.Context = .empty,
    lexicon: Lexicon? = nil, sourceLocation: SourceLocation = #_sourceLocation
) {
    let respeller = lexicon.map(Respeller.init(lexicon:)) ?? bundled
    let result = respeller.respell(text, in: context)
    #expect(
        result == text, Comment(rawValue: "changed to: \(result)"),
        sourceLocation: sourceLocation)

    let spoken = SpokenText.split(text)
    let rules = ContextGuard(lexicon: respeller.lexicon, context: context, text: spoken)
    let found = spoken.units.indices.contains { start in
        (1...min(3, spoken.units.count - start)).contains { length in
            let letters = spoken.letters(from: start, to: start + length)
            return respeller.lexicon.sightings(of: letters)
                .contains { rules.refusal($0, at: start, length: length) == reason }
        }
    }
    #expect(
        found, Comment(rawValue: "no span was refused by \(reason.rawValue)"),
        sourceLocation: sourceLocation)
}

@Test("A name that is also an ordinary word is not written without context")
func doesNotFireOnOrdinaryWords() {
    // The four named in the request, each in a sentence where the everyday
    // word is the right reading.
    expectHeld("mark the boxes before you leave", by: .needsContext)
    expectHeld("will you send it over", by: .needsContext)
    expectHeld("she said grace and sat down", by: .needsContext)
    expectHeld("the swift response surprised everyone", by: .needsContext)
    expectHeld("take a swift walk", by: .needsContext)
    expectHeld("they will mark it as done", by: .needsContext)
    expectHeld("we need to zoom in", by: .needsContext)
    expectHeld("read the cursor position", by: .needsContext)
}

@Test("A context word does not make a verb into a name")
func doesNotFireWhenAVerbsObjectFollows() {
    // "hi" is one of the words that shows a name is meant, so "hi mark" is a
    // greeting to Mark. With an object after it, it is an instruction: the rule
    // looks at the word that follows.
    #expect(respell("hi mark, can you send it") == "hi Mark, can you send it")
    expectHeld("hi, mark the boxes before you go", by: .followedByAVerb)
    expectHeld("email mark the file", by: .followedByAVerb)
    expectHeld("thanks mark it as done", by: .followedByAVerb)
}

@Test("A capital is not evidence, sentence-initial or otherwise")
func doesNotFireOnACapital() {
    // The first word of a sentence is always capitalised, so "Mark" there says
    // nothing about a name. A capital in the middle says nothing either,
    // because the speech model already capitalises every name it recognises: if
    // it had heard the name, the text would already be right. So the capital
    // never decides, and these two differ only in case yet both stay put.
    expectHeld("mark the boxes before you leave", by: .needsContext)
    expectHeld("Mark the boxes before you leave", by: .alreadySpelledThatWay)
    expectHeld("grace under pressure is rare", by: .needsContext)
    expectHeld("swift delivery matters", by: .needsContext)

    // The same word changes only when the sentence gives a reason.
    #expect(respell("hi mark, can you send it") == "hi Mark, can you send it")
    #expect(respell("hi mark, can you send it".capitalized) != "Hi mark, can you send it")
}

@Test("Words in capitals are left alone")
func doesNotFireOnCapitals() {
    expectHeld("TAIL SCALE IS DOWN", by: .allCapitals)
    expectHeld("GIT HUB IS DOWN", by: .allCapitals)
    expectHeld("CLAUDE CODE WROTE IT", by: .allCapitals)
}

@Test("A span of nothing but function words is never a name")
func doesNotFireOnFunctionWords() {
    // A name whose sound matches "in the" proves the rule rather than the list:
    // "Anthea" and "in the" are both "AN0".
    // "in the" and the name "Anthea" are both "AN0", so the sound alone would
    // make a name out of two function words.
    let lexicon = try! Lexicon(entries: [LexiconEntry(spelling: "Anthea")])
    expectHeld("put it in the box", by: .onlyFunctionWords, lexicon: lexicon)
    expectHeld("put in the box", by: .onlyFunctionWords, lexicon: lexicon)
    // The same name is written when the words are not all function words.
    #expect(Respeller(lexicon: lexicon).respell("ask anthea about it") == "ask Anthea about it")
}

@Test("A name is only written over words of about the same length")
func doesNotFireOnOtherLengths() {
    // The keys agree, but the words are two letters longer than the name.
    let lexicon = try! Lexicon(entries: [LexiconEntry(spelling: "Kubernetes")])
    expectHeld("we deployed to cooper netties", by: .wrongLength, lexicon: lexicon)
    #expect(
        bundled.respell("we deployed to cooper netties") == "we deployed to Kubernetes",
        "the shipped list accepts this form, so the length rule is not reached")
}

@Test("A match on three sounds or fewer needs the same letters")
func doesNotFireOnShortKeys() {
    // "reads", "red is" and "Redis" are all "RTS", so the sound alone cannot
    // tell them apart. The letters can.
    expectHeld("she reads the cache every morning", by: .shortSound)
    expectHeld("she reads the cache", by: .shortSound)
    #expect(respell("the redis cache is warm") == "the Redis cache is warm")
}

@Test("Words that merely share consonants are not a name")
func doesNotFireOnDistantLetters() {
    // "opened" and "ubuntu" are both "APNT" and share almost no letters.
    expectHeld("he opened the box", by: .tooManyLetterChanges)
    expectHeld("she opened it slowly", by: .tooManyLetterChanges)
}

@Test("A plural stays a plural")
func doesNotFireOnAPlural() {
    // The final "s" is part of the sound, so a plural never reaches the name.
    for text in ["two git hubs and a switch", "several tail scales", "the dockers are wet"] {
        #expect(respell(text) == text)
    }
}

@Test("Two words are only joined across a plain space or a hyphen")
func doesNotJoinAcrossPunctuation() {
    // A comma, a full stop or a dash is a real break, so the same two words are
    // only one name when nothing but a space stands between them.
    #expect(respell("tale scale is down") == "Tailscale is down")
    #expect(respell("tail-scale is down") == "Tailscale is down")
    for text in ["a tale, scale by two", "a tale. scale by two", "a tale — scale by two"] {
        #expect(respell(text) == text, Comment(rawValue: text))
    }
}

@Test("A single letter never starts a name")
func doesNotFireOnVeryShortText() {
    let lexicon = try! Lexicon(entries: [LexiconEntry(spelling: "Ann")])
    expectHeld("an apple a day", by: .tooFewLetters, lexicon: lexicon)
    #expect(respell("") == "")
    #expect(respell("   ") == "   ")
    #expect(respell("\n\n") == "\n\n")
    #expect(respell("a, i and o") == "a, i and o")
}

@Test("Context inside the name does not count as context for the name")
func doesNotAcceptTheNameAsItsOwnEvidence() {
    // "code" is one of the words that shows "Claude Code" is meant, but here it
    // is part of the thing being matched, so it proves nothing.
    expectHeld("the cat clawed code into the plaster", by: .needsContext)
    expectHeld("clawed code", by: .needsContext)
}

// MARK: - Ordinary English stays ordinary

/// Sentences of the kind someone would dictate, chosen around the words in the
/// name list and the collisions its keys are known to have. None of them may
/// change. The respeller was also run over 9,896 words of held-out prose, where
/// it changed nothing; see the module README.
@Test(
    "Ordinary English is never rewritten",
    arguments: [
        "mark the boxes and leave them by the door",
        "will you check the numbers before friday",
        "she said grace and we all sat down",
        "the swift response from the team was welcome",
        "take a swift walk to the corner shop",
        "he opened the box and found nothing inside",
        "she reads the cache every morning",
        "the red is too bright on this screen",
        "settle the matter before it gets worse",
        "we settled on a price",
        "the waste in the language is obvious",
        "put it in the box on the left",
        "a bit of a mess, but it works",
        "go to the shop and get some milk",
        "I got it from the app store",
        "the cloud is down again",
        "he clawed his way out of the snow",
        "the scale model is on the shelf",
        "a tale of two cities",
        "two git hubs and a switch",
        "the cursor is at the end of the line",
        "put the cursor before the word",
        "send it in a minute or two",
        "the notion that this would work is wrong",
        "there is a linear relationship here",
        "the stripe on the shirt is red",
        "she has a rust patch on the car",
        "the ruby in the ring is small",
        "I drink java every morning",
        "the python escaped from its cage",
        "we need to zoom in on the image",
        "chrome on the bumper is peeling",
        "read the docs before you start",
        "the node in the tree is rotten",
        "there was slack in the schedule",
        "the postman came early",
        "we hugged her before she left",
        "a stable diffusion of ideas",
        "the docker at the port went on strike",
        "he made a mark on the wall",
        "no news is good news",
        "the plot has a linear structure",
        "keep the receipt for the stripe pattern",
        "I will settle for a smaller one",
        "the heron stood in the shallow water",
        "she was quicker to take a hint than he expected",
        "the graph cue is wrong",
        "hi, mark the boxes before you go",
        "the open api spec is ready",
    ])
func leavesOrdinaryEnglishAlone(sentence: String) {
    #expect(respell(sentence) == sentence)
}

/// Every spelling in the list is left exactly as it is, so that running the
/// pass over already-correct text can never make it worse.
@Test("Every spelling in the list survives the pass unchanged")
func spellingsSurviveTheRoundTrip() {
    for entry in bundled.lexicon.entries {
        #expect(
            bundled.respell(entry.spelling) == entry.spelling,
            Comment(rawValue: entry.spelling))
    }
}
