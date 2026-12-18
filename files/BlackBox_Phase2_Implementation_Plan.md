# BlackBox iOS Phase 2 Implementation Plan

**Planning baseline** — `BlackBox-Cam/blackbox-ios`, `develop/main` at `896bc0b`, iOS 18+\
**Product source** — `BlackBox_PRD_Phase2.md`, revision 2\
**Companion** — [BlackBox_Phase2_Feature_Implementation_Guide.md](BlackBox_Phase2_Feature_Implementation_Guide.md)

## 1. Release outcome

Drivers can record a trip with video or without media, reopen the route and distance in Summary and History, and optionally arm a trip between two selected points. An automatic start in the background records tracking data without media. A planned trip stops automatically on reliable arrival. Phase 2 video carries location in its frames. Recorded trip data is saved locally and reviewable from GPS even when routing services are unavailable. Existing drives and clips remain accessible after the location encryption migration. Distribution depends on passing the migration and encryption checks.

The implementation uses the existing SwiftUI, Core Location, AVFoundation, GRDB and MVVM-C foundations. MapKit is the proposed iOS renderer. OSRM Route provides a planned preview. OSRM Match is a separate, evidence-gated improvement to completed trips. The app records and calculates distance from GPS independently of both calls.

## 2. Milestones and dependencies

| Milestone | Depends on | Work | Exit evidence |
| --- | --- | --- | --- |
| **M0 — Baselines and device investigations** | Existing Phase 1 build | Capture an upgrade fixture and baseline video, battery and file sizes. Reproduce the current Pause behaviour by inspecting writer output and time accounting. Test iOS region delivery and high-accuracy tracking while locked, and test Keychain and database access in the eligible background states. Prepare replayable test traces and verify OSRM coverage on target roads. | Recorded device observations for oldest supported and current iOS where available. Agreed behaviour for permission downgrade, suspension, system termination, force-quit and restart before first unlock. Current video and database fixtures preserved. |
| **M1 — Shared trip lifecycle and secure persistence** | M0 fixture and background/key investigation | Move lifecycle ownership outside the recording view. Add mode, planned-trip links, durable transitions and a versioned location store. Migrate historical checkpoints, wire recovery and deletion, and verify real writer Pause before moving to the next milestone. | Phase 1 fixture upgrades and reopens, video still records and shares, and migration can be interrupted and retried. Pause stops accepted media and route samples while preserving previous data. Test repository supports trip creation, replay and recovery without camera access. |
| **M2 — Dense trace, offline distance and trip maps** | M1 | Keep 60-second checkpoints. Add ordered GPS fixes at an adaptive 2–5-second moving target, filtering and encrypted batch writes. Build the offline distance result and MapKit display from the same trace sections. Wire Session Summary and History detail. | Offline drive opens immediately after Stop. Curves, detours and loops render in order. GPS outages and pauses split sections. Legacy maps label sparse data and preserve historical distance. Interrupted recording reopens with a consistent partial result. |
| **M3 — Recording without media** | M1 and shared distance/read contracts from M2 | Add mode selection and an active tracking view. Feed the shared lifecycle and telemetry store with zero camera or microphone activity. Update storage, history, recovery and delete behavior for trips with no chunks. | A full no-media trip succeeds with both media permissions denied. Route, distance, speed and time survive reopen. Background and locked tracking meet the tested device behavior. No audio/video files or media-only actions appear. |
| **M4 — Planned trips and OSRM Route** | M0 background investigation and M3 | Add endpoint selection, an optional planned preview, durable arming, manual override and automatic transitions. Deploy the routing endpoint through the chosen OSRM setup. Preserve offline arming and manual start. | Device matrix proves foreground start, eligible background auto-start without media, and arrival stop. Duplicate events and GPS ambiguity leave trip state consistent. Planned distance differs correctly from a recorded detour. Preview failures leave both confirmed points usable. |
| **M5 — Burned-in location on video** | M1 lifecycle and M2 accepted-fix stream | Add place lookup and capture-time HUD snapshots. Handle stale and missing data and keep formatting off the capture-critical path where possible. Verify rotated chunks, playback, trimming, merging and sharing. | Coordinates and corresponding place names are readable in saved video and remain visible in a player outside BlackBox. Thermal, front/rear capture and audio-sync checks pass on device. |
| **M6 — Map-matching decision and release verification** | M2 baseline and driven-route fixtures. Release sign-off also requires M3–M5. | Compare GPS with OSRM Match. Enable only the matching behavior supported by drive tests. Run the 10-hour storage benchmark, complete the encryption and upgrade checks, and smoke-test the TestFlight build. | Signed-off accuracy and resource measurements, a documented OSRM Match decision, reproducible locked/background behavior, verified encryption and an end-to-end TestFlight pass. |

M1 and M2 are the integration path for both recording modes. Place lookup and HUD prototyping can run alongside planned trips once the accepted-fix contract stabilizes. Routing infrastructure can be prepared during M2. M6 benchmarking can start as soon as M2 produces replayable traces. Keep each change small enough to review and run through its normal app entry point.

## 3. Implementation tasks by area

| Area | Existing entry points | First implementation tasks |
| --- | --- | --- |
| Trip lifecycle | `ActiveSessionViewModel`, `RecordingCoordinator`, `HomeTabView`, `DependencyContainer` | Establish one app-owned controller, a state-transition contract and test doubles for media and location. Route quick-start and planned-trip start through it. Preserve current Home → recording → summary navigation. |
| Persistence and privacy | `DatabaseManager`, `DatabaseManagerProtocol`, `AppLauncher`, `CrashRecoveryService`, `StorageService` | Define the versioned schema and encrypted location interfaces. Build an interruption-safe upgrade path, verify removal of accessible plaintext legacy artifacts and exercise all session deletion paths. |
| GPS, speed and distance | `LocationService`, `SpeedService`, `ActiveSessionViewModel` | Feed ordered callbacks into a shared trace pipeline, write bounded batches, preserve checkpoint cadence and generate one stable local distance result for Summary and History. |
| Map and review | `SessionSummaryViewModel`, `SessionDetailViewModel`, History and Summary views | Add a shared presentation model for planned and recorded geometry, coverage, GPS point inspection and legacy sparse data. Test map failure independently of metrics. |
| Video | `CaptureEngine`, `HUDOverlayRenderer`, existing player, trim, merge and share paths | Add the capture-time overlay value, wire asynchronous lookup and keep the media write path isolated from GPS, database and network work. |
| Routing and triggers | `HomeTabView`, `RecordingCoordinator`, `LocationService`, `AppLauncher`, app lifecycle | Add planned-trip setup and persistent trigger registration. Integrate OSRM Route through a typed client. Only start media with an eligible foreground state. |

## 4. Decisions to close during implementation

| Decision | Proposed starting point | Evidence needed |
| --- | --- | --- |
| GPS sampling and durability | Retain usable fixes at the PRD’s 2–5-second moving target. Keep significant turns and movement boundaries. Flush by time or batch size and at Pause and Stop. | Measured gap/error behavior, battery cost and the amount of time that can be lost on unexpected termination. |
| Background start and arrival | Use operating-system region events as wake-up signals and confirm the transition with reliable location evidence. Persist arming before registration. | Physical device matrix for start, arrival, permission states, locked operation and realistic system interruptions. Measure false triggers and latency. |
| Routing deployment | Deploy one OSRM instance for Ghana behind a BlackBox-owned endpoint. Record graph versions. Keep previews and post-trip matching independent of active trip recording. | Route coverage and performance on target roads, operating cost, data refresh procedure and a trace handling policy. |
| Location encryption | Use authenticated encryption before location payloads are written to GRDB. Choose a Keychain policy compatible with locked tracking after first unlock and explicitly decide restorable backup behavior. | Upgrade and restore tests, file and journal inspection, key-unavailable scenarios and migration with constrained storage. |
| Map matching | Treat GPS as the baseline. Test OSRM Match against the same trace and retain GPS for sections where the match is uncertain or unavailable. | Evidence of route or distance improvement without regressions at parallel roads, loops, gaps or detours. |
| Place labels | Prefer a road or nearby place, then locality. Use bounded lookup and a stale-fix policy. | Validate labels on Ghanaian roads, legibility, network request volume and recording continuity. |

Set numeric acceptance thresholds for distance error, trigger delay and false starts, buffer durability, battery, storage and media regressions before the release run. PRD sizing figures are estimates. Use the measured storage and device results to set budgets. Check the guide for how to collect comparable evidence.

## 5. Release verification

| Gate | Evidence to collect |
| --- | --- |
| **Build and regressions** | Xcode build for the iOS 18 deployment target with strict concurrency. Exercise the Phase 1 normal entry points through video start, pause, resume, stop, History, playback, trim, merge, export and deletion. |
| **Background lifecycle** | Physical iPhones, including iOS 18 and a current version when available. Record authorization, app/device state, trigger outcome, selected and actual mode, time to transition, duplicate count and permission recovery. Confirm zero camera or microphone activity for background auto-start. |
| **Maps and distance** | Replay identical fixtures through GPS and the proposed matcher. Check against the roads actually driven and a vehicle trip-meter reference. Include stationary drift, sharp turns, parallel roads, detours, loops and GPS gaps. Score route correctness separately from distance error. |
| **Storage and battery** | Capture 10 hours of mixed driving with and without media. Record SQLite, WAL and other per-trip route storage, before and after a normal checkpoint, and separate media bytes. Compare energy use and media continuity against the Phase 1 baseline. |
| **Upgrade and privacy** | Pass Phase 1 → Phase 2 migration, retry, interrupted write, low space, unavailable key, deletion and backup/restore policy checks. Inspect destination DB, sidecars, transient files and logs using synthetic coordinates. Existing sessions, media paths and clip provenance survive. |
| **Distribution** | Run a TestFlight install/upgrade on real phones with one recorded video trip and one planned no-media trip. Confirm readable burned-in location after export, route review, recovery and deletion. Record the release decision and remaining limitations. |

If an eligible background auto-start or automatic arrival stop fails in the supported device matrix, keep that feature out of the enabled release until it meets the PRD or the product requirement is revised. If OSRM Match fails its evidence gate, ship the verified GPS route and distance with OSRM Route preview. A failed encryption gate blocks Phase 2 distribution. For rollout problems, disable network refinements or new entry points as appropriate and ship a compatible forward fix for migrated data. An older app build needs explicit compatibility verification before any rollback.

When implementation lands, update the relevant architecture and implementation notes and append the repository changelog. Capture significant decisions on migration, lifecycle and location permissions in the repository’s decisions log. Use the feature guide to scope implementation changes and their PR-level verification.

## References

- [Phase 2 PRD](BlackBox_PRD_Phase2.md)
- [Reviewed repository baseline](https://github.com/BlackBox-Cam/blackbox-ios/commit/896bc0babffde225a1705e8cca638408d166b664)
- [Repository architecture](https://github.com/BlackBox-Cam/blackbox-ios/blob/develop/main/docs/architecture.md) and [implementation notes](https://github.com/BlackBox-Cam/blackbox-ios/blob/develop/main/docs/implementation.md)
- [Apple background location guidance](https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background) and [OSRM API](https://project-osrm.org/docs/v5.24.0/api/)
