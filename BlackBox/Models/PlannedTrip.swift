import Foundation

nonisolated struct PlannedTrip: Identifiable, Equatable, Sendable {
    static let maximumStops = 5

    struct Endpoint: Codable, Hashable, Sendable {
        let latitude: Double
        let longitude: Double
        let name: String

        var isValid: Bool {
            (-90...90).contains(latitude) && (-180...180).contains(longitude)
        }
    }

    struct Stop: Codable, Identifiable, Hashable, Sendable {
        let id: UUID
        let endpoint: Endpoint
    }

    let id: String
    let stops: [Stop]
    let start: Endpoint
    let end: Endpoint
    let requestedMode: TripRecordingMode
    let route: PlannedRoute?
    let automatic: Bool?
    let usesDualCamera: Bool?

    init(id: String = UUID().uuidString, start: Endpoint, end: Endpoint, requestedMode: TripRecordingMode, route: PlannedRoute? = nil, automatic: Bool? = nil, stops: [Stop] = [], usesDualCamera: Bool? = nil) {
        self.id = id
        self.stops = stops
        self.start = start
        self.end = end
        self.requestedMode = requestedMode
        self.route = route
        self.automatic = automatic
        self.usesDualCamera = usesDualCamera
    }
}
