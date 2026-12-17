import CryptoKit
import Foundation

/// The encrypted checkpoint format is independent of the GRDB representation of LocationPoint.
nonisolated struct LocationCheckpointCipher: Sendable {
    private static let recordKind = "BlackBox.locationCheckpoint"
    private let cipher: LocationPayloadCipher

    init(key: SymmetricKey) {
        self.cipher = LocationPayloadCipher(key: key)
    }

    func seal(_ point: LocationPoint) throws -> Data {
        let payload = try JSONEncoder().encode(Payload(point))
        return try cipher.seal(payload, recordKind: Self.recordKind, identity: [point.sessionId, point.id])
    }

    func open(_ envelope: Data, id: String, sessionId: String) throws -> LocationPoint {
        let plaintext = try cipher.open(envelope, recordKind: Self.recordKind, identity: [sessionId, id])
        let payload = try JSONDecoder().decode(Payload.self, from: plaintext)
        return LocationPoint(
            id: id,
            sessionId: sessionId,
            latitude: payload.latitude,
            longitude: payload.longitude,
            altitudeMetres: payload.altitudeMetres,
            speedKmh: payload.speedKmh,
            accuracyMetres: payload.accuracyMetres,
            timestamp: payload.timestamp,
            isEstimated: payload.isEstimated
        )
    }

    private struct Payload: Codable {
        let latitude: Double
        let longitude: Double
        let altitudeMetres: Double?
        let speedKmh: Double
        let accuracyMetres: Double
        let timestamp: Date
        let isEstimated: Bool

        init(_ point: LocationPoint) {
            latitude = point.latitude
            longitude = point.longitude
            altitudeMetres = point.altitudeMetres
            speedKmh = point.speedKmh
            accuracyMetres = point.accuracyMetres
            timestamp = point.timestamp
            isEstimated = point.isEstimated
        }
    }
}
