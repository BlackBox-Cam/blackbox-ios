/// Why BlackBox couldn't start, as the loading screen explains it.
enum LaunchFailure: Sendable {
    /// Anything else: the drives are safe, try again.
    case general
    /// The keychain can't be read until the phone has been unlocked.
    case locked
    /// The key that encrypts saved routes isn't on this phone, e.g. after restoring a backup.
    case keyMissing

    var title: String {
        switch self {
        case .general: "BlackBox couldn’t start"
        case .locked: "Unlock your iPhone to continue"
        case .keyMissing: "Your saved locations can’t be opened"
        }
    }

    var message: String {
        switch self {
        case .general:
            "Your drives are safe on this phone. Try again, and if it keeps happening, restart your phone."
        case .locked:
            "Your drive history is protected until this iPhone has been unlocked. Unlock it, then try again."
        case .keyMissing:
            "The key that protects your saved routes isn’t on this iPhone, for example after restoring from a backup. BlackBox has kept your drive database and changed nothing."
        }
    }

    var systemImage: String {
        switch self {
        case .general: Icon.alert.systemName
        case .locked: "lock"
        case .keyMissing: "key"
        }
    }
}
