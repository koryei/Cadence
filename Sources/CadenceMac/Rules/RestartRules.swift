/// Decides when Cadence may replace itself and restart without anyone noticing.
public enum RestartRules {
    public struct Activity: Sendable, Equatable {
        /// From the first key press until the text has been inserted.
        public var isDictating: Bool
        /// Includes transcribing an old recording again from History.
        public var isTranscribing: Bool
        public var hasOpenWindow: Bool
        /// Seconds since anyone last used the keyboard, mouse or trackpad.
        public var secondsLeftAlone: Double

        public init(
            isDictating: Bool, isTranscribing: Bool, hasOpenWindow: Bool, secondsLeftAlone: Double
        ) {
            self.isDictating = isDictating
            self.isTranscribing = isTranscribing
            self.hasOpenWindow = hasOpenWindow
            self.secondsLeftAlone = secondsLeftAlone
        }

        public var isBusy: Bool { isDictating || isTranscribing || hasOpenWindow }
    }

    static let quietTime = 300.0

    /// Seconds until it is worth looking again, or nil if now is a good moment.
    ///
    /// Asking this rarely matters more than finding the first possible moment: each
    /// look wakes the Mac a little, and an update can wait.
    public static func wait(for activity: Activity) -> Double? {
        if activity.isBusy { return quietTime }
        let missing = quietTime - activity.secondsLeftAlone
        return missing > 0 ? max(missing, 30) : nil
    }

    /// Whether an update the person asked for may start now.
    ///
    /// Open windows and time spent alone do not matter here: Cadence closes its own
    /// windows as it restarts, and someone who pressed the button wants it to happen.
    /// A dictation still does matter, because restarting would lose the words that
    /// are being written.
    public static func canInstallNow(_ activity: Activity) -> Bool {
        !(activity.isDictating || activity.isTranscribing)
    }
}
