import Foundation

nonisolated struct TripTraceFix: Codable, Equatable, Sendable {
    enum Boundary: String, Codable, Sendable {
        case pause
        case gpsGap
    }

    let timestamp: Date
    let latitude: Double
    let longitude: Double
    let accuracyMetres: Double
    let speedMetresPerSecond: Double?
    let precedingBoundary: Boundary?
    var isStationary: Bool?
}
