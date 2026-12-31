import CadenceRespell
import Contacts
import Foundation

/// The names Cadence can know without anyone typing them in.
///
/// They are read on this Mac and held in memory. They are never written to disk,
/// logged or sent. Without access to Contacts, the person's own name still works.
public enum PeopleNames {
    public enum Access: Sendable { case notAsked, granted, denied }

    public static var access: Access {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// macOS asks only once. After that, only System Settings can change it.
    public static func requestAccess() async {
        _ = try? await CNContactStore().requestAccess(for: .contacts)
    }

    /// Reads everything anew. Slow with many contacts, so not for the main thread.
    ///
    /// - Parameter words: the list that is packed into the app.
    public static func load(knownWords words: URL) throws -> PersonalNames {
        let known = try KnownWords(contentsOf: words)
        // The name of the account on this Mac. It needs no permission.
        var own = [NSFullUserName()]
        var others: [String] = []
        if access == .granted {
            let store = CNContactStore()
            let keys =
                [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey]
                as [any CNKeyDescriptor]
            // Without a card of their own this fails, which is fine.
            if let me = try? store.unifiedMeContactWithKeys(toFetch: keys) { own += names(of: me) }
            try? store.enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
                others += names(of: contact)
            }
        }
        return PersonalNames(own: own, others: others, known: known)
    }

    /// Runs the action after Contacts changed.
    public static func onChange(_ action: @escaping @MainActor () -> Void) -> Any {
        NotificationCenter.default.addObserver(
            forName: .CNContactStoreDidChange, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in action() }
        }
    }

    private static func names(of contact: CNContact) -> [String] {
        [contact.givenName, contact.familyName, contact.nickname].filter { !$0.isEmpty }
    }
}
