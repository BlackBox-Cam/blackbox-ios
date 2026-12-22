# Phase 3 M0 baseline

Checked 2026-12-22 at `f0f32d0`. Production source matches the Phase 2 planning baseline at `cba8f70` before the new fixture test. Xcode built the app and test target successfully.

## Phase 2 upgrade inputs

[Phase2UpgradeBaselineTests.swift](../BlackBoxTests/Phase2UpgradeBaselineTests.swift) seeds a disposable SQLite store through the Phase 2 writers and reopens it with the same isolated Keychain service. The fixture includes a completed single-camera drive, a GPS-only session linked to a two-point plan with a saved route preview, a separate armed plan, two video chunks, a saved clip with provenance, and an encrypted trace batch. Additional tests check that exact trace retries produce one batch, conflicting retries preserve the stored fixes, and a rejected plan claim leaves the plan armed for a successful retry after reopen.

For a cross-version check in M1, run the seed on a checkout at `cba8f70` with the fixture test copied into `BlackBoxTests`. Before the fixture cleanup, retain the SQLite store and its matching simulator Keychain service. Open a copy of the store under the Phase 3 reader with that service. The current test exercises the baseline writer and reader in one build. Once the reader or writer changes, keep this baseline seed pinned so the upgrade check still starts with Phase 2 data.

- Synthetic media covers trip wall-clock spans 0–5 and 15–20 seconds. Playback has 10 seconds of footage and reaches trip time 15 seconds at playback time 5 seconds. The paused span has no footage. A standalone macOS replay of the production timeline verified the playback duration, pause boundary and final timestamp.
- Trace fixes occur at 0, 4, 15, 19 and 29 seconds. The 15-second fix starts a new section after Pause. The 29-second fix starts a new section after a GPS gap. Distance remains partial and measures only the two supported legs.
- [Phase 2 GPS replay](../files/phase2/fixtures/gps-replay.json) also supplies independent Pause and outage cases. [Synthetic playback media](../files/phase2/fixtures/synthetic-playback.mp4) can be copied to the fixture chunk and clip paths for playback. FFprobe verified a five-second 1280×720 H.264 stream at 24 fps and five seconds of AAC.
- The older [Phase 1 SQL](../files/phase2/fixtures/phase1-upgrade.sql) remains available for the Phase 1 upgrade path. SQLite reported integrity `ok` and no foreign-key violations.

## Seven-point OSRM check

The public FOSSGIS driving endpoint returned `Ok` for these seven points in the Accra–Tema area, in longitude/latitude order:

```text
-0.1870,5.6037;-0.1695,5.5833;-0.1468,5.5890;-0.1174,5.6100;-0.0830,5.6330;-0.0380,5.6560;0.0003,5.6698
```

Request `/route/v1/driving/{points}?overview=full&geometries=geojson` beneath `https://routing.openstreetmap.de/routed-car`. The response contained seven waypoints, six nonzero legs and route geometry. The reported distance was 40,744.7 m and duration was 4,331.5 s. Repeat against the approved BlackBox Ghana endpoint to close the deployment check. This checkout has no configured `BLACKBOX_OSRM_BASE_URL`.

## Pending verification

Physical-device checks were excluded from this pass. The app and fixture test compiled. The fixture suite runs on the main actor to access the app’s actor-isolated models. Xcode rebuilt the test target with no actor-isolation diagnostics after this change. Simulator execution was unavailable because the local CoreSimulator service could not be reached from the shell.
