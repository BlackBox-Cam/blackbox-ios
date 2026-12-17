nonisolated struct TripTraceBatch: Equatable, Sendable {
    static let maximumFixCount = 32

    let sessionID: String
    let sequence: Int
    let fixes: [TripTraceFix]
}
