import Foundation

/// What BlackBox does while it starts, in order, as the loading screen lists it.
enum LaunchStep: Int, CaseIterable, Identifiable, Sendable {
    /// Opens the database and recovers any drive cut short by a crash.
    case openingDrives
    /// Measures free space.
    case checkingStorage
    /// Picks the video format and sets up the camera.
    case preparingCamera

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .openingDrives: "Opening your drives"
        case .checkingStorage: "Checking storage"
        case .preparingCamera: "Getting the camera ready"
        }
    }
}
