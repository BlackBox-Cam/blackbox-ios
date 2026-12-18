nonisolated struct PlannedRoute: Codable, Equatable, Sendable {
    struct Point: Codable, Equatable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    let points: [Point]
    let distanceMetres: Double
    let graphVersion: String?
}
