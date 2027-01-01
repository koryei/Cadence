import CadenceFormatting
import Testing

private let paths = [
    Example("It is in the drive under reports slash 2025.", "It is in the drive under reports/2025."),
    Example("Make a branch called fix slash login.", "Make a branch called fix/login."),
    Example.unchanged("The branch managers slash prices."),
    Example.unchanged("They went under budget slash costs again."),
]

@Test("Writes a folder or branch path only when one is named", arguments: paths)
func writesNamedPaths(_ example: Example) {
    #expect(TranscriptFormatter.format(example.input) == example.expected)
}
