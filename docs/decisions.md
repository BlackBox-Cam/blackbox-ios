# Architecture decisions

## 2026-12-17 — Phase 2 location checkpoint encryption

Use CryptoKit AES-256-GCM for the first encrypted checkpoint format. A one-byte version precedes CryptoKit's combined nonce, ciphertext, and authentication tag. The record kind, version, session ID, and checkpoint ID are authenticated. The payload contains the fix timestamp and measurements, including the legacy estimated flag.

Use a Keychain item scoped to the app service and provision it only for a store confirmed to have no encrypted data. An existing encrypted store requires a successful key lookup. A missing, malformed, or inaccessible key prevents opening the encrypted data.

The implementation starts with `AfterFirstUnlockThisDeviceOnly` to support the planned locked tracking path after first unlock. The key is device-bound, so an encrypted location database copied to another device cannot be decrypted there with this key. The database file uses Complete Until First User Authentication. Confirm locked-device access, file protection, and the product’s restore policy before distribution.

## 2026-12-17 — Checkpoint migration transaction and cleanup

Use SQLite's rollback journal and one schema transaction to add encrypted checkpoints, verify each decrypted value and the final row count, and drop the legacy checkpoint table with secure deletion enabled. Switching from WAL to the rollback journal lets SQLite checkpoint and remove any existing WAL before conversion. Non-location tables stay in the same database.

Reserve database user version 0 for Phase 1, 1 for committed encryption with cleanup pending, and 2 for the readable encrypted store. A failure during conversion rolls back to the Phase 1 schema. A retry after the schema commit opens with the existing key and reruns VACUUM before allowing normal database use. This removes reusable pages that could contain old coordinates. Physical storage remnants and earlier backups are outside this cleanup.

## 2026-12-17 — App-owned trip records

`DependencyContainer` owns one `TripController` for the current trip. The controller claims the session before startup and claims completion before asynchronous teardown. Writes queue in snapshot order so an earlier status or telemetry write cannot overwrite the completed record. The existing recording view model retains responsibility for the video pipeline while later milestones introduce other start sources.

## 2026-12-17 — Active duration and interrupted trips

Keep wall-clock start and end timestamps separate from active recorded duration. Persist fractional active duration at recorder progress boundaries and use wall-clock duration for legacy rows without an active duration. Recovery uses the latest evidence available for the selected mode and records the interruption explicitly. It does not infer active duration from elapsed wall time across a pause.

## 2026-12-17 — Media setup belongs to video recording

Cold launch and settings synchronization leave the capture graph idle. The video flow owns the permission checks and configures the graph on the capture engine’s serial queue. Camera access is required for video. A disabled or unavailable microphone leaves the video flow usable with audio off.

## 2026-12-17 — GPS trace batching

Retain filtered Core Location fixes with source timestamps and explicit pause and GPS-gap markers. Persist bounded, ordered batches in SQLite with the authenticated location-payload envelope. Use a unique session and sequence pair and accept an exact retry of an existing batch. Keep incomplete trace coverage on the session so readers can distinguish a capture or persistence interruption.

## 2026-12-17 — Recorded distance and coverage

Use the accepted trace for on-device distance. Exclude straight-line links across pauses and GPS outages. Present zero when stationary coverage is sufficient, partial distance when measured sections coexist with unresolved coverage, and unavailable distance when there is no measurable section. Store this state alongside the session value and preserve Phase 1 metrics on rows without it.

## 2026-12-17 — Map presentation preserves original fixes

Use one local route loader for Summary and History. Break the geometry at recorded section boundaries and simplify the render copy with an eight-metre tolerance. The point inspector always uses the original fixes. Older sessions use trusted legacy checkpoints where available, with a lower-detail label. Route loading has a separate state from trip metrics.

## 2026-12-17 — GPS-only trip runtime

Keep the tracking runtime in the dependency container so view navigation does not own the recording lifetime. Reuse the shared trip controller for exclusivity and persistence, and reuse the encrypted trace recorder for location samples. GPS-only drives carry the no-media mode and a zero media size. Video-storage cleanup skips them because they provide no media bytes to reclaim.

## 2026-12-18 — Planned-trip claims

Store the armed plan and the eventual session link in a single SQLite record. Bind the encrypted payload to the plan ID and its armed or claimed identity. Make session creation and plan claiming atomic so competing starts cannot create two drives for one plan.

## 2026-12-18 — Planned route previews and region confirmation

Request routing only on explicit preview and encrypt the saved geometry with the plan. Require a fresh dwell after region entry before an automatic transition. Require departure evidence before beginning arrival confirmation. Preserve the selected plan and recorded trace separately so a suggested road never replaces driven distance.

## 2026-12-18 — Capture-time location overlay

Resolve frame location from the capture clock and a bounded snapshot of timestamped GPS fixes. Keep reverse geocoding off the capture queue and apply place labels only within their lookup area. Persist the overlay as pixels in recorded footage and keep the original sample timing.

## 2026-12-18 — Keep recorded GPS as the route and distance source

M6 retains recorded GPS for release candidates until paired field evidence supports matching. Compare distance error and road correctness separately. A synthetic improvement in distance is insufficient to enable OSRM Match.

## 2026-12-18 — Compact trace payload under the existing encryption envelope

Write new batches as versioned binary values with lossless coordinates and timestamps. Preserve the authenticated record identity and keep a reader for existing encrypted JSON batches. Avoid rewriting historical batches during startup.

## ADR — Phase 3 trip video output and deletion

SQLite owns the identity and lifecycle of a rendered trip video. The primary key is the trip and role. An attempt owns a unique staging filename beside the stable final filename. Publish only after validating playable video. Rename inside the same database write reservation used by trip deletion. A restart after rename can promote the existing final file, while a missing final file leaves the attempt interrupted and retryable. Startup can remove staging files associated with interrupted attempts before the UI starts work.

Record deletion intent before removing trip files. A recorded intent stops new media writes, blocks stale publication and hides the trip from normal reads. Storage cancels current render work and waits for it to settle, then removes trip-owned files and deletes the database row. If deletion stops midway, startup repeats the file removal and the row deletion. Foreign keys remove dependent records. Edited clips own separate files and retain their source identifiers.

## ADR — Phase 3 dual-camera capture and Combined timing

Use one multi-camera capture graph, one microphone, and independent writers at the same compact H.264 preset. Record each writer’s accepted time span on the capture clock. A failed or stalled feed can be disabled while the other writer continues on the existing trip.

Render Combined after the originals are committed. Intersect the saved spans to select which feeds appear in each interval. Preserve the recorded range and source chunk IDs of every published interval in the output catalog. This keeps Combined seek and clip provenance stable when an original file is subsequently unavailable.

## ADR — Phase 3 Trip Only attachment drafts

Reserve an attachment under its trip before writing to a stable file inside the trip directory. Persist capture time and authenticated location metadata as soon as the camera reports the shutter or first video sample. Treat validated bytes as a draft. Publishing the draft is a SQLite state transition, so retries retain the same file and attachment ID.

A trip can finish while an attachment is still being written. Startup validates interrupted files and keeps playable captures with a durable timestamp. Map placement is stored separately from captured media metadata and records whether an accepted fix was selected automatically or assigned manually later. Individual deletion removes the attachment file and record. The trip deletion path removes the entire owned directory.

## ADR — Phase 3 bookmark clip ownership

Keep a bookmark’s timestamp on the trip clock. Use playable media intervals to resolve excerpts and original GPS sections to resolve map positions. A recorded pause or outage contributes no fabricated timeline coverage.

A bookmark clip receives a stable save attempt ID. The storage service pins its source against automatic cleanup while the editor is open and while export runs. It stages the output and persists its validation metadata before renaming it into Clips. Startup discards a staged-only export and reconciles an already-renamed copy into one library item, even when the source trip has since been removed. Clip protection is checked under the database write reservation used by automatic deletion so a protected clip cannot be selected from stale cleanup state.

## 2026-12-22 — Scheduled trips share the recording claim

Schedule confirmations keep an independent ID and revision. A recording claim binds that exact revision to a session while preserving the single ordinary armed plan. Activation and completion enqueue automatic notices through database writes that already own those transitions. This lets recovery distinguish an interrupted recording from an unstarted claim and keeps planned time separate from recording evidence.

## 2026-12-22 — Keep incident suggestions in the Debug pilot

The pilot uses provisional signal thresholds and synthetic replay. General release stays disabled until independently reviewed drives establish false-positive rates, missed events, and usable coverage. The manual bookmark and protected-clip workflows remain available in the release build.

## 2026-12-23 — Restore open stop visits as paused recordings

A planned trip with a durable open visit retains its original identity during cold-start recovery. The driver controls when recording resumes. The resumed trace marks the interruption as a gap. Session completion and closing an open visit use one transaction.
