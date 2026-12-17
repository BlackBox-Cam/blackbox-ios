import CryptoKit
import Foundation

/// The encrypted checkpoint format is independent of the GRDB representation of LocationPoint.
nonisolated struct LocationCheckpointCipher: Sendable {
    enum FormatError: Error {
        case invalidEnvelope
        case unsupportedVersion(UInt8)
    }

    private static let version: UInt8 = 1
    private let key: SymmetricKey

    init(key: SymmetricKey) {
        self.key = key
    }

    func seal(_ point: LocationPoint) throws -> Data {
        let payload = try JSONEncoder().encode(Payload(point))
        let box = try AES.GCM.seal(
            payload,
            using: key,
            authenticating: Self.context(id: point.id, sessionId: point.sessionId)
        )
        guard let combined = box.combined else { throw FormatError.invalidEnvelope }

        var envelope = Data([Self.version])
        envelope.append(combined)
        return envelope
    }

    func open(_ envelope: Data, id: String, sessionId: String) throws -> LocationPoint {
        guard let version = envelope.first else { throw FormatError.invalidEnvelope }
        guard version == Self.version else { throw FormatError.unsupportedVersion(version) }

        let box = try AES.GCM.SealedBox(combined: envelope.dropFirst())
        let plaintext = try AES.GCM.open(
            box,
            using: key,
            authenticating: Self.context(id: id, sessionId: sessionId)
        )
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

    private static func context(id: String, sessionId: String) -> Data {
        var context = Data("BlackBox.locationCheckpoint".utf8)
        context.append(version)
        // Length prefixes keep record identities unambiguous even when an ID contains a delimiter.
        for identifier in [sessionId, id] {
            let bytes = identifier.utf8
            var count = UInt64(bytes.count).bigEndian
            withUnsafeBytes(of: &count) { context.append(contentsOf: $0) }
            context.append(contentsOf: bytes)
        }
        return context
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
