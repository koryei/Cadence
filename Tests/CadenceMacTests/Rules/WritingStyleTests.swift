import CadenceFormatting
import Foundation
import Testing

@testable import CadenceMac

struct WritingStyleTests {
    private func write(
        _ transcript: String, _ style: WritingStyle, lowercase: Bool = false
    ) throws -> String {
        try TextPipeline(matcher: NameMatcher())
            .tidy(transcript, using: [], style: style, startsLowercase: lowercase)
    }

    // MARK: - Choosing

    @Test(arguments: [
        ("com.apple.dt.Xcode", nil, WritingStyle.code),
        ("com.googlecode.iterm2", nil, .terminal),
        ("com.apple.mail", nil, .email),
        ("com.example.unknown", "Inbox - Gmail", .plain),
        ("com.google.Chrome", "Inbox (3) - sam@example.com - Gmail", .email),
        ("com.google.Chrome", "Slack tips for teams - Example", .plain),
        ("com.google.Chrome", nil, .plain),
        // Chat stays plain until someone asks for casual.
        ("com.tinyspeck.slackmacgap", nil, .plain),
    ])
    func theAppInFrontDecides(id: String, title: String?, expected: WritingStyle) {
        #expect(Settings().style(for: FrontApp(bundleID: id, windowTitle: title)) == expected)
    }

    @Test func thePersonsChoiceOutranksOurs() throws {
        var settings = Settings()
        settings.isCasualInChat = true
        settings.styleChoices = [
            StyleChoice(bundleID: "com.apple.mail", appName: "Mail", style: .plain)
        ]
        let reopened = try JSONDecoder().decode(
            Settings.self, from: JSONEncoder().encode(settings))
        #expect(reopened.style(for: FrontApp(bundleID: "com.apple.mail")) == .plain)
        let whatsApp = FrontApp(bundleID: "com.apple.Safari", windowTitle: "(3) WhatsApp")
        #expect(reopened.style(for: whatsApp) == .casual)
    }

    // MARK: - Writing

    @Test(arguments: [
        ("Git status.", "git status"),
        ("Git commit dash dash amend.", "git commit --amend"),
        ("Get rebase dash i main.", "git rebase -i main"),
        ("Docker build .", "docker build ."),
        // A mark on its own is an argument, and an option already has its dash.
        ("ls ?", "ls ?"),
        ("ls dash -l", "ls dash -l"),
        ("git push dash dash --force", "git push dash dash --force"),
        // About a command, or no command at all.
        ("Git push is failing again.", "Git push is failing again."),
        ("Make the tests pass.", "Make the tests pass."),
        ("CD sales are down.", "CD sales are down."),
    ])
    func commandsAreWrittenAsTyped(spoken: String, expected: String) throws {
        #expect(try write(spoken, .terminal) == expected)
    }

    /// A line break in a terminal runs whatever stands before it.
    @Test func aTerminalNeverGetsALineBreak() throws {
        for text in [
            "Remove the folder. New line. Then stop.", "One\ntwo. New paragraph. Three.",
            "Number one, build, number two, test.",
        ] {
            #expect(try !write(text, .terminal).contains(where: \.isNewline), "\(text)")
        }
    }

    @Test func codeKeepsItsCaseAndNumbers() throws {
        #expect(
            try write("undo my last get commit in docker on port eight thousand", .code)
                == "undo my last git commit in docker on port eight thousand")
        #expect(try write("Do I get commit access?", .code) == "Do I get commit access?")
        #expect(try write("push it to git hub", .code) == "push it to GitHub")
    }

    @Test(arguments: [
        (
            "Hi, Priya. Just confirming our walkthrough. See you then Dana.",
            "Hi Priya,\n\nJust confirming our walkthrough.\n\nSee you then,\nDana"
        ),
        (
            "Hey, just wanted to say great job. Thanks.",
            "Hey,\n\nJust wanted to say great job.\n\nThanks."
        ),
        (
            "Hi everyone, the gate opens at nine. Thank you. Andre Williams.",
            "Hi everyone,\n\nThe gate opens at nine.\n\nThank you,\nAndre Williams"
        ),
        ("I will send the report on Monday", "I will send the report on Monday."),
        // No greeting and no sign-off, only words that look like them.
        ("Hi Sam is a strange name.", "Hi Sam is a strange name."),
        ("Which shop do you like? Best Buy.", "Which shop do you like? Best Buy."),
    ])
    func emailsAreLaidOut(spoken: String, expected: String) throws {
        #expect(try write(spoken, .email) == expected)
    }

    @Test func casualOnlyTouchesOneShortMessage() throws {
        #expect(try write("Sounds good.", .casual) == "Sounds good")
        #expect(try write("Sounds good.", .casual, lowercase: true) == "sounds good")
        #expect(try write("Will is here.", .casual, lowercase: true) == "Will is here")
        #expect(try write("It works. Thanks.", .casual) == "It works. Thanks.")
        #expect(try write("Is it done?", .casual) == "Is it done?")
        #expect(try write("Meet me at 7 p.m.", .casual) == "Meet me at 7 p.m.")
    }

    // MARK: - Speed

    private static let isOptimisedBuild: Bool = {
        #if DEBUG
            false
        #else
            true
        #endif
    }()

    @Test(.enabled(if: isOptimisedBuild, "Needs -c release"))
    func everythingFitsItsTimeLimit() throws {
        func fastest(_ work: () throws -> Void) rethrows -> Duration {
            try (0..<100).map { _ in try ContinuousClock().measure(work) }.min()!
        }
        let settings = Settings()
        let app = FrontApp(
            bundleID: "com.google.Chrome", windowTitle: "Inbox (3) - sam@example.com - Gmail")
        let choosing = fastest { _ = settings.style(for: app) }

        // A usual dictation of about 15 seconds.
        let pipeline = try TextPipeline(matcher: NameMatcher())
        let spoken = """
            Hi Sam, um, I looked at the numbers again and we need two things. Number one, a \
            new quote from the printer, number two, forty five more chairs for the hall. Send \
            it to Bob, wait no, Alice. Thanks, Rachel.
            """
        let writing = fastest { _ = pipeline.tidy(spoken, using: [], style: .email) }
        print("SPEED style \(choosing), whole pipeline \(writing)")
        #expect(choosing < .microseconds(200))
        #expect(writing < .milliseconds(2))
    }
}
