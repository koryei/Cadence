import CadenceCleanup
import CadenceCore
import CadenceMac

/// Explains why something could not be saved, in words fit to show people.
func explain(_ error: any Error) -> String {
    switch error {
    case let error as VocabularyError: error.description
    case let error as VocabularyStore.StorageError: error.description
    case let error as EngineError: error.description
    default: "Your change couldn't be saved. Check that this Mac has free space."
    }
}
