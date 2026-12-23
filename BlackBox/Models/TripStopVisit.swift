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
    /// Set when the driver skipped this stop; `arrival` is then where they were at the time.
    /// Optional so visits saved before skipping existed still decode.
    var skippedAt: Date?

    var isSkipped: Bool { skippedAt != nil }
    var arrivalTime: Date { manualArrivalAt ?? arrival.timestamp }
    var isOpen: Bool { !resumed && endedAt == nil && skippedAt == nil }
    var dwellEnd: Date? { departure ?? endedAt }
}
