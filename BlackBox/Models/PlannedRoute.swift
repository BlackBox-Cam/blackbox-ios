nonisolated struct PlannedRoute: Codable, Equatable, Sendable {
    struct Point: Codable, Equatable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    let points: [Point]
    let distanceMetres: Double
    let graphVersion: String?
    /// The routing service's driving time estimate, for "about 24 min". `nil` for plans saved before it was kept.
    let durationSeconds: Double?

    init(points: [Point], distanceMetres: Double, graphVersion: String?, durationSeconds: Double? = nil) {
        self.points = points
        self.distanceMetres = distanceMetres
        self.graphVersion = graphVersion
        self.durationSeconds = durationSeconds
    }
}
