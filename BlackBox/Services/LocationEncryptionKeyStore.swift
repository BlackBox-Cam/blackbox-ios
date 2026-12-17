import CryptoKit
import Foundation
import Security

nonisolated struct LocationEncryptionKeyStore: Sendable {
    enum KeyError: Error {
        case missingKey
        case invalidKeyData
        case keychain(OSStatus)
    }

    private let service: String

    init(service: String) {
        self.service = service
    }

    /// Use when opening an encrypted store. A missing or inaccessible key prevents opening it.
    func loadExistingKey() throws -> SymmetricKey {
        var query = itemQuery
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true

        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess:
            guard let data = result as? Data, data.count == 32 else {
                throw KeyError.invalidKeyData
            }
            return SymmetricKey(data: data)
        case errSecItemNotFound:
            throw KeyError.missingKey
        case let status:
            throw KeyError.keychain(status)
        }
    }

    /// The caller must first establish that no existing encrypted store needs a key.
    func provisionKeyForUnencryptedStore() throws -> SymmetricKey {
        do {
            return try loadExistingKey()
        } catch KeyError.missingKey {
            let key = SymmetricKey(size: .bits256)
            var item = itemQuery
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            item[kSecValueData as String] = key.withUnsafeBytes { Data($0) }

            switch SecItemAdd(item as CFDictionary, nil) {
            case errSecSuccess:
                return key
            case errSecDuplicateItem:
                return try loadExistingKey()
            case let status:
                throw KeyError.keychain(status)
            }
        }
    }

    private var itemQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "location-encryption-v1",
            kSecUseDataProtectionKeychain as String: true
        ]
    }
}
