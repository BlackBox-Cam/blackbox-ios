import Foundation

/// A stop the driver added during a trip: either where they are now (Stop here) or a place ahead
/// (Add a stop). It joins the trip's itinerary just before the stop that was next when it was
/// added, so the planned stops keep their order. Stored encrypted with the trip.
nonisolated struct TripAddedStop: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let endpoint: PlannedTrip.Endpoint
    let addedAt: Date
    /// The stop that was next when this one was added; nil when it went after every other stop.
    let before: UUID?

    var stop: PlannedTrip.Stop { PlannedTrip.Stop(id: id, endpoint: endpoint) }

    /// Planned stops in their order, with added stops placed in the order they were added.
    static func itinerary(planned: [PlannedTrip.Stop], added: [TripAddedStop]) -> [PlannedTrip.Stop] {
        var stops = planned
        for stop in added.sorted(by: { ($0.addedAt, $0.id.uuidString) < ($1.addedAt, $1.id.uuidString) }) {
            if let before = stop.before, let index = stops.firstIndex(where: { $0.id == before }) {
                stops.insert(stop.stop, at: index)
            } else {
                stops.append(stop.stop)
            }
        }
        return stops
    }
}
