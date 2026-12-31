import CadenceCleanup
import CadenceFormatting
import CadenceMac
import CadenceRespell
import Foundation

// Reads transcripts as JSON lines with an "id" and a "text", and writes the same
// lines with the text the app would insert on a fresh install.
//
//   TidyTranscripts < transcripts.jsonl > tidied.jsonl
//   TidyTranscripts --cleanup-only < transcripts.jsonl > before.jsonl
//
// "--names NAMES KNOWN-WORDS" adds people's names, one on each line of a file, as if they
// were in Contacts. KNOWN-WORDS is packaging/known-words.txt.
//
// A line may also have a "style", such as "email", as if that app were in front.
//
// "--cleanup-only" applies the fixed cleanup rules alone, as versions before the
// formatter and the name list did.

struct Line: Codable {
    let id: String
    var text: String
    var style: WritingStyle?
}

let cleanupOnly = CommandLine.arguments.contains("--cleanup-only")
let folder = FileManager.default.temporaryDirectory
    .appendingPathComponent("tidy-transcripts-\(UUID().uuidString)")
let vocabulary = VocabularyStore(directory: folder, matcher: try NameMatcher())
if let option = CommandLine.arguments.firstIndex(of: "--names") {
    let names = try String(contentsOfFile: CommandLine.arguments[option + 1], encoding: .utf8)
    let known = URL(fileURLWithPath: CommandLine.arguments[option + 2])
    vocabulary.setNames(
        PersonalNames(
            own: [], others: names.split(separator: "\n").map(String.init),
            known: try KnownWords(contentsOf: known)))
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

while let input = readLine() {
    var line = try JSONDecoder().decode(Line.self, from: Data(input.utf8))
    line.text = cleanupOnly ? TranscriptCleaner.clean(line.text) : vocabulary.clean(line.text, style: line.style ?? .plain)
    print(String(decoding: try encoder.encode(line), as: UTF8.self))
}
