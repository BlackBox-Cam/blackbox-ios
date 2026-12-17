import Foundation
import GRDB

nonisolated struct LocationPoint: Codable, Equatable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var sessionId: String
    var latitude: Double
    var longitude: Double
    var altitudeMetres: Double?
    var speedKmh: Double
    var accuracyMetres: Double
    var timestamp: Date
    var isEstimated: Bool = false
}

nonisolated extension LocationPoint: FetchableRecord, PersistableRecord {
    static let databaseTableName = "locationPoint"
}
