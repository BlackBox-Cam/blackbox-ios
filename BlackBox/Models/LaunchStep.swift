import Foundation

/// What BlackBox does while it starts, in order, as the loading screen lists it.
enum LaunchStep: Int, CaseIterable, Identifiable, Sendable {
    /// Opens the database and recovers any drive cut short by a crash.
    case openingDrives
    /// Measures free space.
    case checkingStorage
    /// Loads settings and assembles the app services.
    case loadingSettings

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .openingDrives: "Opening your drives"
        case .checkingStorage: "Checking storage"
        case .loadingSettings: "Loading your settings"
        }
    }
}
