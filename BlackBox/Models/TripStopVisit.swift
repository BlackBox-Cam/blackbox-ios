import Foundation

nonisolated struct TripStopVisit: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let arrival: TripTraceFix
    var departure: Date?
    var resumed = false
    var endedAt: Date?

    var dwellEnd: Date? { departure ?? endedAt }
}
