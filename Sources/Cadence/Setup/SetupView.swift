import CadenceMac
import SwiftUI

struct SetupView: View {
    @State var model: SetupModel
    let key: HotkeyChoice
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            page
                .id(model.step)
                .transition(.opacity)
                .frame(maxWidth: 380, maxHeight: .infinity)
            StepDots(current: model.step)
                .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LiquidMetal(calm: [CGRect(x: 0.2, y: 0.18, width: 0.6, height: 0.7)])
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.step)
        .task { await model.watch() }
    }

    @ViewBuilder private var page: some View {
        switch model.step {
        case .welcome:
            SetupPage(
                symbol: nil, showsAppIcon: true, title: "Welcome to Cadence",
                text: "Hold a key, speak, and let go. Your words appear wherever you're typing.",
                note: "Everything you say stays on this Mac."
            ) {
                Button("Get Started", action: model.begin).primary()
            }
        case .microphone:
            SetupPage(
                symbol: "mic", title: "Allow the microphone",
                text: model.isMicrophoneDenied
                    ? "The microphone is switched off for Cadence. Switch it on in System Settings."
                    : "Cadence listens only while you dictate."
            ) {
                Button(
                    model.isMicrophoneDenied ? "Open System Settings" : "Allow Microphone",
                    action: model.allowMicrophone
                ).primary()
            }
        case .accessibility:
            SetupPage(
                symbol: "accessibility", title: "Allow Accessibility access",
                text: "This lets Cadence notice your dictation key and type at your cursor in any app.",
                note: model.isWaitingForAccessibility
                    ? "Switch on Cadence in the list. If it is already on, switch it off and on again."
                    : nil
            ) {
                Button(
                    model.isWaitingForAccessibility ? "Open System Settings" : "Allow Access",
                    action: model.allowAccessibility
                ).primary()
            }
        case .contacts:
            SetupPage(
                symbol: "person.crop.circle", title: "Get names right",
                text: "With access to Contacts, Cadence can spell the names of people you know.",
                note: "Names are read on this Mac and never saved or sent. Cadence works without this."
            ) {
                Button("Allow Contacts", action: model.allowContacts).primary()
                Button("Not Now", action: model.skipContacts).buttonStyle(.brand)
            }
        case .model:
            SetupPage(
                symbol: "arrow.down.circle", title: "One download to go",
                text: "Cadence needs one \(SpeechModel.of(model.mode).size.formatted(.byteCount(style: .file))) file to understand speech. After this, it uses the internet only to look for new versions, which you can switch off."
            ) {
                DownloadControls(
                    state: model.download, start: model.startDownload, cancel: model.cancelDownload)
            }
        case .tryIt:
            SetupPage(
                symbol: nil, title: "Try it",
                text: "Hold \(key.title), say something, and let go.",
                note: "Tap the key twice to have your words typed as you speak. Press Esc to cancel."
            ) {
                PracticeField(text: $model.practiceText)
                Button("Done", action: model.finish).primary()
            }
        }
    }
}

/// The shared layout of all pages, so that nothing shifts between them.
private struct SetupPage<Controls: View>: View {
    let symbol: String?
    var showsAppIcon = false
    let title: String
    let text: String
    var note: String?
    @ViewBuilder let controls: Controls

    var body: some View {
        VStack(spacing: 12) {
            if showsAppIcon {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
            }
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 44, weight: .regular))
                    .foregroundStyle(Brand.cream)
                    .frame(height: 60)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(Brand.title(28))
                .accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(Brand.quiet)
            if let note {
                Text(note).font(Brand.small).foregroundStyle(Brand.quiet)
            }
            VStack(spacing: 16) { controls }
                .padding(.top, 12)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        // Measured from the top, so that titles stay in place between pages.
        .padding(.top, symbol == nil ? 40 : 72)
    }
}

private struct DownloadControls: View {
    let state: SetupModel.Download
    let start: () -> Void
    let cancel: () -> Void

    var body: some View {
        switch state {
        case .notStarted:
            Button("Download", action: start).primary()
        case .running(let progress) where progress >= 1:
            ProgressView { Text("Getting the model ready") }
        case .running(let progress):
            ProgressView(value: progress) {
                Text("Downloading").frame(maxWidth: .infinity, alignment: .leading)
            } currentValueLabel: {
                Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
            .frame(width: 280)
            Button("Cancel", action: cancel).buttonStyle(.brand)
        case .failed(let message):
            // Without a set width the window is sized as if this wrapped after every
            // word, which stretches it far down the screen.
            ProblemText(message).frame(width: 320)
            Button("Try Again", action: start).primary()
        }
    }
}

private struct PracticeField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        TextEditor(text: $text)
            .font(Brand.body)
            .multilineTextAlignment(.leading)
            .scrollContentBackground(.hidden)
            .padding(8)
            .frame(height: 120)
            .card(radius: 12)
            .focused($isFocused)
            .onAppear { isFocused = true }
            .accessibilityLabel("Practice field")
    }
}

private struct StepDots: View {
    let current: SetupStep

    var body: some View {
        HStack(spacing: 8) {
            ForEach(SetupStep.allCases, id: \.self) { step in
                Circle()
                    .fill(step == current ? Brand.orange : Brand.cream.opacity(0.3))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(current.rawValue + 1) of \(SetupStep.allCases.count)")
    }
}

extension View {
    /// The one button that leads on, which also answers to Return.
    fileprivate func primary() -> some View {
        buttonStyle(BrandButtonStyle(isPrimary: true, isLarge: true)).keyboardShortcut(.defaultAction)
    }
}
