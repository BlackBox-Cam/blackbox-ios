import CryptoKit
import Foundation
import Testing
@testable import BlackBox

struct TracePayloadTests {
    private let date = Date(timeIntervalSinceReferenceDate: 780_000_001.123456)

    @Test func readsLegacyJSONAndRoundTripsBinaryWithoutLosingPrecision() throws {
        let fixes = [
            TripTraceFix(
                timestamp: date, latitude: 5.62123456789, longitude: -0.210987654321,
                accuracyMetres: 7.25, speedMetresPerSecond: nil, precedingBoundary: .pause
            ),
            TripTraceFix(
                timestamp: date.addingTimeInterval(2.4), latitude: 5.62133456789, longitude: -0.210987654321,
                accuracyMetres: 5.5, speedMetresPerSecond: 7.125, precedingBoundary: .gpsGap, isStationary: false
            )
        ]

        let legacy = try JSONEncoder().encode(fixes)
        let compact = try TripTracePayload.encode(fixes)
        #expect(try TripTracePayload.decode(legacy) == fixes)
        #expect(try TripTracePayload.decode(compact) == fixes)
        #expect(compact.count < legacy.count)
        #expect(throws: TripTracePayload.FormatError.self) {
            try TripTracePayload.decode(Data(compact.dropLast()))
        }
        #expect(throws: TripTracePayload.FormatError.self) {
            try TripTracePayload.decode(compact + Data([0]))
        }
    }

    @Test func checkpointCipherRejectsTamperingAndRecordSwaps() throws {
        let cipher = LocationCheckpointCipher(key: SymmetricKey(size: .bits256))
        let checkpoint = LocationPoint(
            id: "fix", sessionId: "trip", latitude: 5.6, longitude: -0.2,
            speedKmh: 20, accuracyMetres: 5, timestamp: date
        )
        let payload = try cipher.seal(checkpoint)
        #expect(try cipher.open(payload, id: checkpoint.id, sessionId: checkpoint.sessionId) == checkpoint)
        #expect(throws: (any Error).self) {
            try cipher.open(payload, id: checkpoint.id, sessionId: "some-other-trip")
        }
        var modified = payload
        modified[modified.count - 1] ^= 1
        #expect(throws: (any Error).self) {
            try cipher.open(modified, id: checkpoint.id, sessionId: checkpoint.sessionId)
        }
    }
}
