import Foundation

nonisolated struct TripStopVisit: Codable, Equatable, Identifiable, Sendable {
    enum TransitionSource: String, Codable, Sendable {
        case manual
        case detected
    }

    let id: UUID
    let arrival: TripTraceFix
    var manualArrivalAt: Date?
    var arrivalSource: TransitionSource?
    var departure: Date?
    var departureSource: TransitionSource?
    var resumedAt: Date?
    var resumeSource: TransitionSource?
    var resumed = false
    var endedAt: Date?

    var arrivalTime: Date { manualArrivalAt ?? arrival.timestamp }
    var isOpen: Bool { !resumed && endedAt == nil }
    var dwellEnd: Date? { departure ?? endedAt }
}
