import AppKit
import CadenceFormatting
import CadenceMac
import SwiftUI
import UniformTypeIdentifiers

/// How text should look in each app. Everything here is optional: without it,
/// Cadence goes by what it knows about the app in front.
struct WritingSettings: View {
    let store: SettingsStore
    @State private var settings: CadenceMac.Settings
    @State private var problem: String?

    init(store: SettingsStore) {
        self.store = store
        _settings = State(initialValue: store.current)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Casual style in chat apps", isOn: $settings.isCasualInChat)
                if settings.isCasualInChat || settings.styleChoices.contains(where: { $0.style == .casual }) {
                    Toggle("Start casual messages in lowercase", isOn: $settings.startsCasualLowercase)
                }
            } footer: {
                Text("Leaves out the full stop after one short sentence.")
                    .font(Brand.small).foregroundStyle(Brand.quiet)
            }

            Section {
                Toggle("Clear text by voice", isOn: $settings.clearsByVoice)
            } footer: {
                Text(
                    """
                    Say “start over” or “scratch that” as a sentence of its own, and only what \
                    you say after it is inserted. The rest stays in History.
                    """
                )
                .font(Brand.small).foregroundStyle(Brand.quiet)
            }

            Section {
                ForEach($settings.styleChoices) { $choice in
                    HStack {
                        Picker(choice.appName, selection: $choice.style) {
                            ForEach(WritingStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        Button {
                            settings.styleChoices.removeAll { $0.id == choice.id }
                        } label: {
                            Label("Remove \(choice.appName)", systemImage: "minus.circle")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless)
                        .help("Go back to the automatic style")
                    }
                }
                Button("Add App…", action: addApp).buttonStyle(.brand)
            } header: {
                Text("Style for an app")
            } footer: {
                Text(
                    """
                    Cadence already knows common code editors, terminals, email and chat apps. \
                    Add an app here to choose its style yourself.
                    """
                )
                .font(Brand.small).foregroundStyle(Brand.quiet)
            }
            if let problem { ProblemText(problem) }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onChange(of: settings) { _, new in save(new) }
    }

    /// Only what this page shows, so that it cannot undo a change made elsewhere.
    private func save(_ new: CadenceMac.Settings) {
        do {
            try store.update {
                $0.isCasualInChat = new.isCasualInChat
                $0.startsCasualLowercase = new.startsCasualLowercase
                $0.clearsByVoice = new.clearsByVoice
                $0.styleChoices = new.styleChoices
            }
            problem = nil
        } catch {
            problem = explain(error)
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let id = Bundle(url: url)?.bundleIdentifier else {
            problem = "Cadence can't tell which app this is, so it can't have its own style."
            return
        }
        problem = nil
        guard !settings.styleChoices.contains(where: { $0.bundleID == id }) else { return }
        let app = FrontApp(bundleID: id)
        settings.styleChoices.append(
            StyleChoice(
                bundleID: id, appName: url.deletingPathExtension().lastPathComponent,
                style: settings.style(for: app)))
    }
}

extension WritingStyle {
    fileprivate var title: String {
        switch self {
        case .plain: "Plain"
        case .code: "Code"
        case .terminal: "Terminal"
        case .email: "Email"
        case .casual: "Casual"
        }
    }
}
