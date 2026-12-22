import Foundation

nonisolated struct TripTemplate: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let plan: PlannedTrip
}
