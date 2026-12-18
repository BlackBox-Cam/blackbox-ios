import CryptoKit
import Foundation

/// Authenticated envelope shared by location records. Each record kind has its own context.
nonisolated struct LocationPayloadCipher: Sendable {
    enum FormatError: Error {
        case invalidEnvelope
        case unsupportedVersion(UInt8)
    }

    private static let version: UInt8 = 1
    private let key: SymmetricKey

    init(key: SymmetricKey) {
        self.key = key
    }

    func seal(_ payload: Data, recordKind: String, identity: [String]) throws -> Data {
        let box = try AES.GCM.seal(
            payload, using: key, authenticating: Self.context(recordKind: recordKind, identity: identity)
        )
        guard let combined = box.combined else { throw FormatError.invalidEnvelope }
        var envelope = Data([Self.version])
        envelope.append(combined)
        return envelope
    }

    func open(_ envelope: Data, recordKind: String, identity: [String]) throws -> Data {
        guard let version = envelope.first else { throw FormatError.invalidEnvelope }
        guard version == Self.version else { throw FormatError.unsupportedVersion(version) }

        let box = try AES.GCM.SealedBox(combined: envelope.dropFirst())
        return try AES.GCM.open(
            box, using: key, authenticating: Self.context(recordKind: recordKind, identity: identity)
        )
    }

    private static func context(recordKind: String, identity: [String]) -> Data {
        var context = Data(recordKind.utf8)
        context.append(version)
        // Length prefixes keep record identities unambiguous even when an ID contains a delimiter.
        for identifier in identity {
            let bytes = identifier.utf8
            var count = UInt64(bytes.count).bigEndian
            withUnsafeBytes(of: &count) { context.append(contentsOf: $0) }
            context.append(contentsOf: bytes)
        }
        return context
    }
}
