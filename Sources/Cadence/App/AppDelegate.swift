import AppKit
import CadenceCore
import CadenceMac

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var services: Services?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        Task { await start() }
    }

    private func start() async {
        do {
            let folder = try AppFolder()
            // After an update, the old version may need a few seconds to close.
            let isUpdate = CommandLine.arguments.contains(Updater.restartArgument)
            try await folder.claim(waitingUpTo: isUpdate ? .seconds(30) : .zero)
            // Recovers recordings after a crash, which can take a moment.
            let history = try await Task.detached { try HistoryStore(directory: folder.history) }.value
            let services = Services(folder: folder, history: history)
            self.services = services
            services.start(opensSetup: !isUpdate)
        } catch AppFolder.Failure.alreadyInUse {
            // Another copy is running and already has the menu bar icon.
            NSApp.terminate(nil)
        } catch {
            // Without its folder Cadence could not keep anyone's words safe.
            let alert = NSAlert()
            alert.messageText = "Cadence can't open its folder"
            alert.informativeText = """
                Check that this Mac has free space, then open Cadence again.

                \(error.localizedDescription)
                """
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    /// Opening Cadence again from Finder is how people look for a window. A click on
    /// the Dock icon only brings back the window that is already open.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if AppWindow.isAnyOpen { return true }
        services?.showMostUsefulWindow()
        return false
    }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard let services else { return .terminateNow }
        Task {
            await services.finishBeforeQuitting()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
