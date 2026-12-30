import CoreGraphics
import CoreAudio
import Darwin
import Foundation

/// Puts back what a run changed, however the run ends.
///
/// Two things are borrowed while measuring: the default input device, so that
/// the app under test records from the virtual one, and the dictation key,
/// which may still be held when a person stops the run with Ctrl-C. Both are
/// given back from the normal exit, from a thrown error, from Ctrl-C and from a
/// fatal signal.
///
/// `kill -9` and a kernel panic cannot be caught, which is why the device that
/// was used is also named in the report: a reader can put it back by hand.
enum ExitGuard {
    /// Call once, before anything is changed. Safe to call more than once.
    static func install() {
        _ = atexit(putEverythingBack)
        for number in [SIGINT, SIGTERM, SIGHUP, SIGQUIT, SIGSEGV, SIGBUS, SIGABRT, SIGILL] {
            _ = signal(number, putEverythingBackAndExit)
        }
    }
}

/// Called by `atexit`, where locks and allocation are allowed again.
private func putEverythingBack() {
    DefaultInput.restore()
    HeldKey.releaseIfNeeded()
}

/// Runs in a signal handler, so the device is put back first and the program
/// exits immediately afterwards.
private let putEverythingBackAndExit: @convention(c) (Int32) -> Void = { number in
    DefaultInput.restore()
    HeldKey.releaseIfNeeded()
    _exit(128 + number)
}

/// The keys this program is holding down, so that an exit in the middle of a
/// clip can let go of them. A modifier left down would follow the person into
/// every other app.
enum HeldKey {
    nonisolated(unsafe) private static var codes: [UInt16] = []

    /// Call before the first key event goes out, so a failure halfway through
    /// is still cleaned up.
    static func remember(_ codes: [UInt16]) { self.codes = codes }

    static func forget() { codes = [] }

    /// Lets go of every key still held, newest first. Safe to call more than once.
    static func releaseIfNeeded() {
        let held = codes
        codes = []
        guard !held.isEmpty, let source = CGEventSource(stateID: .hidSystemState) else { return }
        for code in held.reversed() {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { continue }
            event.flags = CGEventFlags(rawValue: 0)
            event.post(tap: .cghidEventTap)
        }
    }
}
