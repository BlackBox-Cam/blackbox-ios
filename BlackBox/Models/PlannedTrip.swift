import Foundation

nonisolated struct PlannedTrip: Identifiable, Equatable, Sendable {
    struct Endpoint: Codable, Hashable, Sendable {
        let latitude: Double
        let longitude: Double
        let name: String

        var isValid: Bool {
            (-90...90).contains(latitude) && (-180...180).contains(longitude)
        }
    }

    let id: String
    let start: Endpoint
    let end: Endpoint
    let requestedMode: TripRecordingMode
    let route: PlannedRoute?
    let automatic: Bool?

    init(id: String = UUID().uuidString, start: Endpoint, end: Endpoint, requestedMode: TripRecordingMode, route: PlannedRoute? = nil, automatic: Bool? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.requestedMode = requestedMode
        self.route = route
        self.automatic = automatic
    }
}
