import CadenceFormatting
import Testing

/// One transcription and the text it should become.
struct Example: CustomTestStringConvertible {
    let input: String
    let expected: String
    var testDescription: String { input.debugDescription }

    init(_ input: String, _ expected: String) {
        self.input = input
        self.expected = expected
    }

    /// Text that must come out exactly as it went in.
    static func unchanged(_ input: String) -> Example { Example(input, input) }
}
