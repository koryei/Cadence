/// The pages of the first-run setup, in order.
public enum SetupStep: Int, Sendable, CaseIterable {
    case welcome, microphone, accessibility, contacts, model, tryIt

    /// What is already in place. Setup looks at the facts instead of remembering
    /// a page number, so it resumes correctly even if a permission was withdrawn
    /// or the model was deleted in the meantime.
    public struct Facts: Sendable, Equatable {
        public var hasStarted: Bool
        public var hasMicrophone: Bool
        public var hasAccessibility: Bool
        /// Allowed, refused or skipped: any answer will do, because Contacts are
        /// optional.
        public var hasAnsweredContacts: Bool
        public var hasModel: Bool
        public var hasFinished: Bool

        public init(
            hasStarted: Bool, hasMicrophone: Bool, hasAccessibility: Bool,
            hasAnsweredContacts: Bool, hasModel: Bool, hasFinished: Bool
        ) {
            self.hasStarted = hasStarted
            self.hasMicrophone = hasMicrophone
            self.hasAccessibility = hasAccessibility
            self.hasAnsweredContacts = hasAnsweredContacts
            self.hasModel = hasModel
            self.hasFinished = hasFinished
        }

        /// Everything needed for dictation is in place.
        public var isReady: Bool { hasMicrophone && hasAccessibility && hasModel }
    }

    /// The first page that still has something to do, or nil if none has.
    public static func next(for facts: Facts) -> SetupStep? {
        if !facts.hasStarted { return .welcome }
        if !facts.hasMicrophone { return .microphone }
        if !facts.hasAccessibility { return .accessibility }
        // Nobody who has finished setup is called back for something optional.
        if !facts.hasAnsweredContacts, !facts.hasFinished { return .contacts }
        if !facts.hasModel { return .model }
        return facts.hasFinished ? nil : .tryIt
    }
}
