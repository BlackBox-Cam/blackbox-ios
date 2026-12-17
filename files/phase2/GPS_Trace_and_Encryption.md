# Dense GPS trace, encrypted storage and compatibility

[Phase 2 guide index](../BlackBox_Phase2_Feature_Implementation_Guide.md) · [PRD](../BlackBox_PRD_Phase2.md) · [Implementation plan](../BlackBox_Phase2_Implementation_Plan.md)

**Existing entry points** — `LocationService`, `ActiveSessionViewModel`’s checkpoint and speed tasks, `DatabaseManager`, `DatabaseManagerProtocol`, `StorageService`, `AppLauncher`, `CrashRecoveryService`.

### Capture and batching

1. Extend the existing location adapter to pass useful ordered fixes and permission changes into the shared controller. Use each fix’s own timestamp and accuracy. Preserve valid speed for telemetry independently of the stored trace cadence. Treat stale, duplicate and invalid measurements explicitly. Gate all samples by trip identity and recorded interval, including queued callbacks delivered after Pause or Stop.
2. Keep the 60-second checkpoint writes. Add a filtered trace in both modes with the 2–5-second moving target and retention around turns, stops and restarts. Skip repetitive stationary points. Record explicit boundaries for pauses, long gaps and stretches with unavailable GPS. Keep existing speed units and define average/top speed handling for valid, stationary and unavailable speed using Phase 1 expectations.
3. Buffer trace fixes by trip using a bounded maximum age and size. Sealing and GRDB writes run outside the main actor and capture queues. Persist by stable trip and batch sequence in order, with retry-safe writes. Flush pending accepted data on Pause and Stop. Persist asynchronously during recording so process death can lose at most the measured uncommitted window. On writes blocked by low storage or unavailable encryption keys, expose a durable failure or partial state, enforce a bounded buffer and prevent plaintext spill. Use deterministic replay from committed batches to compute recovery results.

### Proposed SQLite records

| Record | Fields and behavior |
| --- | --- |
| Session additions | Actual mode, state and timestamps, media availability, start/stop reason, recorded distance availability and source/revision. Default existing sessions to the compatible legacy video representation. Preserve original IDs, media paths and historically saved distance. |
| Location checkpoint payload | Preserve the Phase 1 checkpoint contract through a compatibility adapter. Store the sensitive contents as ciphertext and keep only indexing metadata required by existing reads. Audit player and summary callers that use these points. |
| Trace batch | Trip ID, monotonic batch sequence and codec/key metadata. Encode compact timestamp deltas, coordinates, optional speed, accuracy and boundary flags in an encrypted payload. Preserve section identity across batches. A uniqueness constraint makes retry and recovery idempotent. |
| Planned trip | Durable armed/claimed/cancelled state, chosen mode, routing state and resulting trip reference. Encrypt endpoints, labels and applicable planned geometry. Keep plan IDs separate from captured fixes. |
| Recorded route and metrics | Versioned distance and coverage. If geometry is materialized, encrypt coordinates and tie it to the same revision as the distance it represents. Store one clear reference to the committed result so Summary and History see a consistent pair. |

### Encryption and migration

1. Implement authenticated location-payload encryption before persistence. A proposed native approach is CryptoKit AES-GCM with a Keychain-managed key, a versioned envelope and fresh nonces. Bind ciphertext to its record kind, trip and sequence where practical to detect payload swaps. Keep coordinates, place labels and serialized routes out of debug logs, export diagnostics and plaintext scratch files. Use encrypted payloads for new and migrated checkpoints, accepted traces, cached endpoints and derived geometry.
2. Choose Keychain accessibility and database file protection together. For a device-only key, `AfterFirstUnlockThisDeviceOnly` is a candidate for reading after the first unlock while the phone is locked again. Verify backup and restore consequences before selecting it. Block or defer location persistence when the key or protected files are unavailable, and surface that state. A missing key for an existing encrypted store must never cause the app to silently mint a replacement and overwrite user data. Define recovery, upgrade and device transfer behavior explicitly. [Apple AES-GCM](https://developer.apple.com/documentation/cryptokit/aes/gcm) · [Apple Keychain accessibility](https://developer.apple.com/documentation/security/ksecattraccessibleafterfirstunlockthisdeviceonly)
3. Build a versioned migration before ordinary database writers or recovery start. One approach is a protected staging database alongside the legacy store. Read legacy checkpoints through SQLite, encrypt before inserting, and copy required non-location records with their IDs and media paths intact. Verify row counts, referential integrity and decrypted checkpoint equivalence. Checkpoint and close staging and legacy connections before activating the replacement. Use durable migration phases and a same-volume activation strategy so a relaunch can distinguish an incomplete staging copy from the active migrated store. Keep the legacy copy recoverable until the replacement has been verified. Exercise failure at every phase, including insufficient storage and termination during activation.
4. After verified activation, remove obsolete legacy files and applicable journals, WAL and stale staging copies. Inspect the migrated store and app-visible files for known synthetic plaintext coordinates. Include existing backup policy and migration failure states in the release checks. Update all manual and automatic deletion paths to remove linked route data and reconcile counters. Calculate route storage across the SQLite files and any related files. SQLite may retain reusable pages, so report logical data removal separately from device bytes reclaimed. [SQLite temporary files](https://sqlite.org/tempfiles.html) · [SQLite write-ahead logging](https://sqlite.org/wal.html)

**Verify** — Round-trip encoding, invalid and tampered payloads, key-path failure, device locked after first unlock, restart before first unlock, offline upgrade of the Phase 1 fixture, interrupted migration, active-trip write interruption, batch replay and deletion. Measure location storage from a 10-hour mixed-drive run including database, WAL and any non-database route storage. Record before/after checkpoints and separate video bytes so the route budget can be set from evidence.

## Related guides

- [REC-01 — Shared trip lifecycle and recording without media](Recording_Without_Media.md)
- [DIST-01 — Driven distance and OSRM Match](Driven_Distance.md)
- [Implementation checks across features](Verification.md)
