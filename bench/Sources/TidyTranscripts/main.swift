import CadenceCleanup
import CadenceFormatting
import CadenceMac
import Foundation

// Reads transcripts as JSON lines with an "id" and a "text", and writes the same
// lines with the text the app would insert on a fresh install.
//
//   TidyTranscripts < transcripts.jsonl > tidied.jsonl
//   TidyTranscripts --cleanup-only < transcripts.jsonl > before.jsonl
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
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

while let input = readLine() {
    var line = try JSONDecoder().decode(Line.self, from: Data(input.utf8))
    line.text = cleanupOnly ? TranscriptCleaner.clean(line.text) : vocabulary.clean(line.text, style: line.style ?? .plain)
    print(String(decoding: try encoder.encode(line), as: UTF8.self))
}
