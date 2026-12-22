import Foundation

nonisolated struct TripBookmark: Identifiable, Equatable, Sendable {
    enum Origin: String, Codable, Sendable {
        case recording
        case playback
        case suggestion
    }

    struct Position: Codable, Equatable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    static func excerptWindow(at date: Date) -> Range<Date> {
        date.addingTimeInterval(-30)..<date.addingTimeInterval(15)
    }

    let id: UUID
    let sessionID: String
    let timestamp: Date
    let origin: Origin
    let position: Position?
}
