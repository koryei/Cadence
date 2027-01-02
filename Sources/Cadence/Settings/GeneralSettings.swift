import CadenceMac
import SwiftUI

struct GeneralSettings: View {
    struct Actions {
        var modeSwitch: ModeSwitch
        var setHotkey: @MainActor (HotkeyChoice) throws -> Void
        var setAutomaticUpdates: @MainActor (Bool) throws -> Void
        var requestContacts: @MainActor () async -> Void
        var showFiles: @MainActor ([URL]) -> Void
    }

    let actions: Actions
    let updater: Updater
    let damagedFiles: [URL]
    @State var hotkey: HotkeyChoice
    @State private var login = LoginItem.state
    @State private var contacts = PeopleNames.access
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                Picker("Mode", selection: mode) {
                    ForEach(DictationMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Default is the most accurate. Ultra Fast is quicker and makes more mistakes.")
                    .font(Brand.small).foregroundStyle(Brand.quiet)
            }

            Section {
                Picker("Dictation key", selection: $hotkey) {
                    ForEach(HotkeyChoice.allCases) { Text("\($0.title)  \($0.symbol)").tag($0) }
                }
            } footer: {
                Text(keyHelp).font(Brand.small).foregroundStyle(Brand.quiet)
            }

            Section {
                Toggle("Open Cadence at login", isOn: opensAtLogin)
                if login == .needsApproval {
                    LabeledContent("macOS needs your approval") {
                        Button("Open Login Items") { LoginItem.openSettings() }
                    }
                }
            }

            Section {
                Toggle("Update automatically", isOn: updatesAutomatically)
                LabeledContent {
                    if updater.installableVersion != nil {
                        Button("Update Now") { updater.updateNow() }
                    } else {
                        Button("Check Now") { updater.checkNow() }
                            .disabled(updater.status == .checking)
                    }
                } label: {
                    Text("Version \(Updater.currentVersion)")
                    Text(updater.status.description)
                        .font(Brand.small).foregroundStyle(Brand.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Text(
                    """
                    Cadence looks for a new version about once a day and sends nothing about you. \
                    When this is off, Cadence uses the internet only if you click Check Now.
                    """
                )
                    .font(Brand.small).foregroundStyle(Brand.quiet)
            }

            Section {
                permission("Microphone", Permissions.microphone == .granted, page: .microphone)
                permission("Accessibility", Permissions.hasAccessibility, page: .accessibility)
                if contacts == .notAsked {
                    LabeledContent("Contacts (optional)") {
                        Button("Allow") {
                            Task {
                                await actions.requestContacts()
                                contacts = PeopleNames.access
                            }
                        }
                    }
                } else {
                    permission("Contacts (optional)", contacts == .granted, page: .contacts)
                }
            } header: {
                Text("Permissions")
            } footer: {
                Text("Contacts help Cadence spell names. They are never saved or sent.")
                    .font(Brand.small).foregroundStyle(Brand.quiet)
            }

            if !damagedFiles.isEmpty {
                Section {
                    LabeledContent("Some dictionary entries or snippets couldn't be read") {
                        Button("Show File") { actions.showFiles(damagedFiles) }
                    }
                } footer: {
                    Text("Cadence kept the original file and uses every entry it could read.")
                        .font(Brand.small).foregroundStyle(Brand.quiet)
                }
            }
            if let problem { ProblemText(problem) }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .buttonStyle(.brand)
        .onChange(of: hotkey) { _, choice in
            attempt { try actions.setHotkey(choice) }
        }
    }

    private var keyHelp: String {
        let help = "Hold to talk, or tap twice to have words typed as you speak. Esc cancels."
        guard hotkey == .globe else { return help }
        return help + " In System Settings, under Keyboard, set the Globe key to Do Nothing."
    }

    private var mode: Binding<DictationMode> {
        Binding {
            actions.modeSwitch.mode
        } set: { choice in
            attempt { try actions.modeSwitch.choose(choice) }
        }
    }

    private var opensAtLogin: Binding<Bool> {
        Binding {
            login != .off
        } set: { isOn in
            do {
                try LoginItem.set(isOn)
                problem = nil
            } catch {
                problem = "macOS didn't accept the change. Move Cadence to the Applications folder and try again."
            }
            login = LoginItem.state
        }
    }

    private var updatesAutomatically: Binding<Bool> {
        Binding {
            updater.isAutomatic
        } set: { isOn in
            attempt { try actions.setAutomaticUpdates(isOn) }
        }
    }

    private func permission(
        _ name: String, _ isGranted: Bool, page: Permissions.SettingsPage
    ) -> some View {
        LabeledContent(name) {
            if isGranted {
                Text("Allowed")
            } else {
                Button("Open System Settings") { Permissions.openSettings(page) }
            }
        }
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
            problem = nil
        } catch {
            problem = explain(error)
        }
    }
}

/// Why the last change was refused.
struct ProblemText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Brand.orange)
        }
            .font(Brand.small)
            .fixedSize(horizontal: false, vertical: true)
    }
}
