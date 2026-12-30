import CadenceMac
import SwiftUI

struct SettingsView: View {
    let general: GeneralSettings.Actions
    let vocabulary: VocabularyStore
    let initialHotkey: HotkeyChoice

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettings(
                    actions: general, damagedFiles: vocabulary.damagedCopies, hotkey: initialHotkey)
            }
            Tab("Dictionary", systemImage: "character.book.closed") {
                DictionarySettings(store: vocabulary)
            }
            Tab("Snippets", systemImage: "text.badge.plus") {
                SnippetSettings(store: vocabulary)
            }
        }
        .padding(12)
    }
}
