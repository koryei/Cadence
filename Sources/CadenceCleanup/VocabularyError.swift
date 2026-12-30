/// Why a dictionary entry or snippet was refused, in words fit to show people.
public enum VocabularyError: Error, Equatable, CustomStringConvertible {
    case emptySpelling
    case emptyHeardForm(written: String)
    /// The shared form, then the spellings of the two entries that claim it.
    case duplicateDictionaryForm(String, String, String)
    case emptyTrigger
    case emptyExpansion(trigger: String)
    case duplicateTrigger(String)

    public var description: String {
        switch self {
        case .emptySpelling:
            "A dictionary entry needs a spelling."
        case .emptyHeardForm(let written):
            "Each way \"\(written)\" might be heard needs a letter or number."
        case .duplicateDictionaryForm(let form, let first, let second):
            "\"\(form)\" is in the dictionary twice, for \"\(first)\" and \"\(second)\"."
        case .emptyTrigger:
            "A snippet's trigger needs a letter or number."
        case .emptyExpansion(let trigger):
            "The snippet \"\(trigger)\" has no text to insert."
        case .duplicateTrigger(let trigger):
            "Two snippets use the trigger \"\(trigger)\"."
        }
    }
}
