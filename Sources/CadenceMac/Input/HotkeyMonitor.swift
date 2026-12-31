import AppKit
import CadenceCore

/// Watches the dictation key in every app.
///
/// This needs only the Accessibility permission. While Cadence is idle it is
/// told about modifier keys and nothing else. Ordinary keys are watched only
/// during a dictation, to notice Esc and shortcuts, and are never recorded.
@MainActor
public final class HotkeyMonitor {
    private static let escapeKey: UInt16 = 53

    public var choice: HotkeyChoice
    /// Receives events with their time, in seconds since the Mac started.
    public var onEvent: ((HotkeyGesture.Event, Double) -> Void)?
    private var modifierMonitors: [Any] = []
    private var typingMonitors: [Any] = []

    public init(choice: HotkeyChoice) { self.choice = choice }

    /// Call again after Accessibility was granted, because monitors added before
    /// that never receive anything.
    public func start() {
        stop()
        modifierMonitors = monitor(.flagsChanged) { [weak self] keyCode, flags, time in
            guard let self, let event = self.choice.event(keyCode: keyCode, flags: flags) else {
                return
            }
            self.onEvent?(event, time)
        }
    }

    public func stop() {
        watchesTyping = false
        modifierMonitors.forEach(NSEvent.removeMonitor)
        modifierMonitors = []
    }

    /// Turn this on only while there is a dictation.
    public var watchesTyping = false {
        didSet {
            guard watchesTyping != oldValue else { return }
            typingMonitors.forEach(NSEvent.removeMonitor)
            typingMonitors = []
            guard watchesTyping else { return }
            typingMonitors = monitor(.keyDown, ignoresOwnKeys: true) { [weak self] keyCode, _, time in
                self?.onEvent?(keyCode == Self.escapeKey ? .escape : .otherKey, time)
            }
        }
    }

    /// Whether the dictation key is down right now, asked of the keyboard rather
    /// than worked out from events, some of which may never have arrived.
    public var isKeyDown: Bool {
        CGEventSource.keyState(.combinedSessionState, key: choice.key.rawValue)
    }

    /// Whether Esc is down right now. macOS keeps Option-Esc for a shortcut of its
    /// own and tells no other app about it, so while Option is held to talk, asking
    /// the keyboard is the only way to notice Esc.
    public var isEscapeDown: Bool {
        CGEventSource.keyState(.combinedSessionState, key: Self.escapeKey)
    }

    /// One monitor for other apps and one for Cadence's own windows.
    ///
    /// - Parameter ignoresOwnKeys: in Live Stream Mode Cadence presses Command-V
    ///   during a dictation. Taken for typing, that would undo the closing tap.
    private func monitor(
        _ type: NSEvent.EventTypeMask, ignoresOwnKeys: Bool = false,
        handler: @escaping @MainActor (_ keyCode: UInt16, _ flags: UInt, _ time: Double) -> Void
    ) -> [Any] {
        let global = NSEvent.addGlobalMonitorForEvents(matching: type) { event in
            if ignoresOwnKeys, Self.isOwn(event) { return }
            let (keyCode, flags, time) = (event.keyCode, event.modifierFlags.rawValue, event.timestamp)
            MainActor.assumeIsolated { handler(keyCode, flags, time) }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: type) { event in
            if ignoresOwnKeys, Self.isOwn(event) { return event }
            let (keyCode, flags, time) = (event.keyCode, event.modifierFlags.rawValue, event.timestamp)
            MainActor.assumeIsolated { handler(keyCode, flags, time) }
            return event
        }
        return [global, local].compactMap { $0 }
    }

    nonisolated private static func isOwn(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid())
    }
}
