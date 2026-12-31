import CadenceFormatting
import Testing

@Test("Clears what came before a command of its own", arguments: [
    ("The meeting is at noon. Scratch that. It is at one.",
     "The meeting is at noon. Scratch that.", "It is at one."),
    ("One.\nStart over.\nTwo. Start over. Three.", "One. Start over. Two. Start over.", "Three."),
    ("Never mind this. Scratch that", "Never mind this. Scratch that", ""),
])
func clearsByVoice(spoken: String, discarded: String, kept: String) throws {
    let split = try #require(StartOver.split(spoken))
    #expect(split.discarded == discarded)
    #expect(split.kept == kept)
}

/// Each of these would throw away words that were meant.
@Test("Ordinary speech clears nothing", arguments: [
    "It failed. Let's start over.", "It failed. Start over with the new design.",
    "It itches. Scratch that itch.", "We failed, start over, and try again.",
    "It failed. Start over, and use blue.", "Start over.", "Do we start over?",
    "It failed. Start over?",
    // An aside or a quote is not a request.
    "Keep the draft. (Start over. Then compare both.)",
    "Keep the draft. (It is old. Start over. Then compare both.)",
    "He was clear. “Start over. Then call me.”",
])
func ordinarySpeechClearsNothing(_ text: String) {
    #expect(StartOver.split(text) == nil)
}

/// Why this is not decided while the key is held: at a pause of 0.3 seconds, the
/// draft of an ordinary sentence can look exactly like the command.
@Test("A draft cannot be told apart from the command")
func aDraftIsNotEnough() {
    #expect(StartOver.split("It failed. Start over.") != nil)
    #expect(StartOver.split("It failed. Start over with the new design.") == nil)
}
