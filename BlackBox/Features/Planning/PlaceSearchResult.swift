import Foundation

/// One place-search match: the endpoint it would set, a short area line ("Jungle Avenue, East Legon"),
/// and, once the other end of the trip is known, how far it is from there.
struct PlaceSearchResult: Identifiable, Hashable {
    let endpoint: PlannedTrip.Endpoint
    let area: String?
    var distanceMetres: Double?

    var id: PlannedTrip.Endpoint { endpoint }
}
