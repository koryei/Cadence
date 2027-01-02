import AppKit
import CadenceCore
import CadenceMac

/// Connects the dictation key, the session and the pill.
@MainActor
final class DictationController {
    /// Asked before each dictation. If it returns false, it has already shown
    /// the user what is missing.
    var isReady: () -> Bool = { true }
    /// Called after each dictation, however it ended.
    var didFinish: () -> Void = {}

    private let session: DictationSession
    private let monitor: HotkeyMonitor
    private let pill: Pill
    private var gesture = HotkeyGesture()
    /// The number of the newest dictation. Only that one is on the pill.
    private var newest: Int?
    /// An earlier dictation went wrong while the next one was already on the pill. The
    /// person is told when that one is over.
    private var earlierProblem: PillMessage?
    /// True from the first press until the session reports a result for the newest one.
    private var isBusy = false {
        didSet { monitor.watchesTyping = isBusy }
    }
    /// From the first key press until the text has been inserted.
    var isDictating: Bool { isBusy || gesture.isActive }
    private var cancellation: HotkeyGesture.Cancellation?
    private var isHandsFree = false
    /// Live Stream Mode only types there, whatever comes to the front later.
    private var startApp: Int32?
    private var tapTimer: Task<Void, Never>?
    private var releaseWatch: Task<Void, Never>?

    init(session: DictationSession, monitor: HotkeyMonitor, pill: Pill) {
        self.session = session
        self.monitor = monitor
        self.pill = pill
    }

    func start() {
        monitor.onEvent = { [weak self] event, time in self?.handle(event, at: time) }
        Task { [weak self, updates = session.updates] in
            for await update in updates { self?.take(update) }
        }
        observeInterruptions()
    }

    // MARK: - From key to session

    private func handle(_ event: HotkeyGesture.Event, at time: Double) {
        if case .escape = event, !gesture.isActive, isBusy {
            // The text is being prepared, and may already be on its way.
            cancel(.byUser)
            return
        }
        let action = gesture.handle(event, at: time)
        followGesture()
        switch action {
        case .start: begin()
        case .finish: session.release()
        case .handsFree:
            isHandsFree = true
            session.goLive(in: startApp)
            pill.update { $0.isHandsFree = true }
        case .cancel(let reason): cancel(reason)
        case nil: break
        }
    }

    private func begin() {
        // The previous dictation may still be being written. The session keeps them apart.
        guard isReady() else {
            gesture.reset()
            followGesture()
            return
        }
        isBusy = true
        isHandsFree = false
        cancellation = nil
        startApp = NSWorkspace.shared.frontmostApplication?.processIdentifier
        newest = session.press()
    }

    private func cancel(_ reason: HotkeyGesture.Cancellation) {
        cancellation = reason
        session.cancel()
        if reason == .typing { pill.hide() }
    }

    // MARK: - From session to pill

    private func take(_ update: DictationUpdate) {
        if update.dictation == newest {
            show(update.state)
        } else if update.state.isMissingText {
            earlierProblem = PillMessage(update.state, cancellation: nil)
        }
    }

    private func show(_ state: DictationState) {
        switch state {
        case .preparing, .listening:
            guard cancellation == nil else { return }
            // Levels arrive about 30 times a second, often enough to catch a key
            // press, so this needs no timer.
            if gesture.isHolding, monitor.isEscapeDown {
                return handle(.escape, at: Self.now)
            }
            if case .listening(let level) = state {
                pill.showListening(level: level, isHandsFree: isHandsFree)
            } else {
                pill.showPreparing()
            }
        case .processing:
            // The microphone may have failed while the key was still down.
            gesture.reset()
            followGesture()
            if cancellation == nil { pill.showProcessing() }
        case .inserted, .savedToHistoryOnly, .failed:
            gesture.reset()
            followGesture()
            isBusy = false
            didFinish()
            let message = PillMessage(state, cancellation: cancellation)
            // A problem of this one matters more than an earlier one's.
            if let shown = state.isMissingText ? message : earlierProblem ?? message {
                pill.show(shown)
            } else {
                pill.hide()
            }
            earlierProblem = nil
        }
    }

    // MARK: - Timing, only during a dictation

    /// Runs after every change of the gesture.
    private func followGesture() {
        tapTimer?.cancel()
        tapTimer = nil
        if let deadline = gesture.deadline {
            tapTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, deadline - Self.now)))
                guard !Task.isCancelled else { return }
                self?.handle(.timeout, at: Self.now)
            }
        }
        if !gesture.isHolding {
            releaseWatch?.cancel()
            releaseWatch = nil
        } else if releaseWatch == nil {
            watchForMissedRelease()
        }
    }

    /// While a password field has the keyboard, macOS reports no keys to other
    /// apps. If the key is let go then, nobody says so and recording would go on.
    private func watchForMissedRelease() {
        releaseWatch = Task { [weak self] in
            // Some keyboards may never show up in this check. Only trust "up"
            // from one that has also been seen "down".
            var wasSeenDown = false
            while true {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, let self else { return }
                if monitor.isKeyDown {
                    wasSeenDown = true
                } else if wasSeenDown {
                    handle(.up, at: Self.now)
                    return
                }
            }
        }
    }

    /// Seconds since the Mac started, the same clock that key events use.
    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Recording must not carry on behind a locked screen or a closed lid.
    private func observeInterruptions() {
        let interrupt: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in self?.handle(.interrupted, at: Self.now) }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main, using: interrupt)
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: interrupt)
    }
}
