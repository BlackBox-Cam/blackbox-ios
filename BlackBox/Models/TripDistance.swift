nonisolated struct TripDistance: Equatable, Sendable {
    enum Coverage: String, Codable, Sendable {
        case available
        case partial
        case unavailable
    }

    let metres: Double
    let coverage: Coverage

    static let unavailable = Self(metres: 0, coverage: .unavailable)
}
