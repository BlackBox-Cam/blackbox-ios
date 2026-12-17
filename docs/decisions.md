# Architecture decisions

## 2026-12-17 — Phase 2 location checkpoint encryption

Use CryptoKit AES-256-GCM for the first encrypted checkpoint format. A one-byte version precedes CryptoKit's combined nonce, ciphertext, and authentication tag. The record kind, version, session ID, and checkpoint ID are authenticated. The payload contains the fix timestamp and measurements, including the legacy estimated flag.

Use a Keychain item scoped to the app service and provision it only for a store confirmed to have no encrypted data. An existing encrypted store requires a successful key lookup. A missing, malformed, or inaccessible key prevents opening the encrypted data.

The implementation starts with `AfterFirstUnlockThisDeviceOnly` to support the planned locked tracking path after first unlock. The key is device-bound, so an encrypted location database copied to another device cannot be decrypted there with this key. Confirm locked-device access, file protection, and the product's restore policy before activating migration.
