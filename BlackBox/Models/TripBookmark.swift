import Foundation

nonisolated struct TripBookmark: Identifiable, Equatable, Sendable {
    enum Origin: String, Codable, Sendable {
        case recording
        case playback
    }

    struct Position: Codable, Equatable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    let id: UUID
    let sessionID: String
    let timestamp: Date
    let origin: Origin
    let position: Position?
}
