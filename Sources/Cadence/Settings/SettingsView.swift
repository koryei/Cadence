import CadenceMac
import SwiftUI

struct SettingsView: View {
    enum Page: String, CaseIterable {
        case general = "General"
        case writing = "Writing"
        case dictionary = "Dictionary"
        case snippets = "Snippets"
    }

    let general: GeneralSettings.Actions
    let updater: Updater
    let settings: SettingsStore
    let vocabulary: VocabularyStore
    let initialHotkey: HotkeyChoice
    @State var page = Page.general

    var body: some View {
        VStack(spacing: 0) {
            PageTabs(page: $page)
                .padding(.top, 44)
                .padding(.bottom, 14)
            Group {
                switch page {
                case .general:
                    GeneralSettings(
                        actions: general, updater: updater,
                        damagedFiles: vocabulary.damagedCopies, hotkey: initialHotkey)
                case .writing: WritingSettings(store: settings)
                case .dictionary: DictionarySettings(store: vocabulary)
                case .snippets: SnippetSettings(store: vocabulary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            // Colour along the top only, so that the settings themselves stay calm.
            LiquidMetal(calm: [CGRect(x: 0, y: 0.26, width: 1, height: 0.74)])
        }
        .ignoresSafeArea()
    }
}

/// The pages, with a marker that slides to the chosen one.
private struct PageTabs: View {
    @Binding var page: SettingsView.Page
    @Namespace private var marker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsView.Page.allCases, id: \.self) { choice in
                Button {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { page = choice }
                } label: {
                    Text(choice.rawValue)
                        .font(Brand.strong)
                        .foregroundStyle(choice == page ? Brand.ink : Brand.cream)
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .background {
                            if choice == page {
                                Capsule().fill(Brand.cream)
                                    .matchedGeometryEffect(id: "marker", in: marker)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(choice == page ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Brand.ink, in: .capsule)
        .overlay(Capsule().strokeBorder(Brand.line))
    }
}
