import CoreGraphics

public enum LastInput {
    /// Seconds since anyone used the keyboard, mouse or trackpad in any app. macOS
    /// keeps count, so Cadence does not have to watch.
    public static var secondsAgo: Double {
        // "Any kind of event". Swift has no name for this value from Apple's C headers.
        guard let anything = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anything)
    }
}
