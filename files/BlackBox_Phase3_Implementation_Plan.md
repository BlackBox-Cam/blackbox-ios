# BlackBox iOS Phase 3 Implementation Plan

**Planning baseline** — `BlackBox-Cam/blackbox-ios` `develop/main` at `cba8f70`, iOS 18+\
**Date** — 22 December 2026\
**Product source** — [Phase 3 PRD](BlackBox_PRD_Phase3.md), Library revision 4\
**Companion** — [Feature guide index](BlackBox_Phase3_Feature_Implementation_Guide.md)

## 1. Release outcome

One dual-camera drive saves Rear only, Front only and Combined. A Trip Only drive can save a photo or short video at its capture time and location while GPS tracking continues. Drivers can mark moments, review the route alongside footage, and protect saved clips. Planned trips support ordered stops, timed stop visits, one-time scheduling from a freshly chosen current location, and reusable templates. GPS-only trips offer a GPX trace or a summary without precise locations. Suggested incident bookmarks require a separate road-test decision before they are enabled.

Keep Phase 2 device verification in the release checklist for flows this phase builds on. The repository has an app-owned trip controller, encrypted location stores, a two-point OSRM client, route inspection UI, recording chunks, playback and export. Extend these entry points. The feature guides label new boundaries as proposals so they can be adjusted to fit the implementation.

## 2. Milestones and exit criteria

| Milestone | Depends on | Work | Exit evidence |
| --- | --- | --- | --- |
| **P3-M0 — Device feasibility and fixtures** | Phase 2 checkout | Measure simultaneous front/rear capture, shared clocks, audio routing, heat and disk use with two writers. Test one combined render after Stop. Investigate scheduled-start evaluation on foreground/reopen, geofence wake and locked background. Capture Phase 2 upgrade fixtures and recorded drives with pauses or gaps. | Proposed supported camera configurations, stable capture and audio timing, a measured rendering and storage profile, and a real-device scheduling behavior table. Confirm available OSRM point limits before deploying ordered stops. |
| **P3-M1 — Shared identity, timeline and persistence** | M0 fixtures | Add compatible media roles and availability, trip-absolute time mapping, encrypted coordinate-bearing payloads, planned itinerary identity and idempotent persistence. Centralize trip deletion, media work cancellation, and recovery for pending output. | Existing Phase 2 trips, clips, previews and routes reopen. Fixtures prove rollback or safe retry on migration failure, no duplicate recovered media, and consistent pause/gap mapping. |
| **P3-M2 — Dual-camera recordings and review** | M0 feasible configurations, M1 media contract | Implement live two-feed capture, synchronized originals, combined render, view selection, recovery and role-specific playback/export. Enable the video-drive portion of REVIEW-01. | A real drive with Pause, Resume and rollover yields one History entry and three independently playable/shareable views. Verify low-space render retry, thermal fallback visibility and phase 2 single-camera playback. |
| **P3-M3 — Trip Only attachments and review** | M1 trip/media contract | Add explicit foreground capture with permissions, durable saves and drafts, timestamped placement, pins, thumbnails and item deletion. Complete the attachment portion of REVIEW-01. | Photo and short video save and reopen with GPS still active. Verify denial, stale GPS, manual placement, stop-during-capture resolution and storage cleanup. |
| **P3-M4 — Bookmarks, map playback and protected clips** | M1 timeline, M2 role selection for dual-camera acceptance, M3 shared review contract | Add recording/playback bookmarks, route-to-time and time-to-route navigation, and camera-specific trim outputs with protection. | Fixtures and device tests verify one bookmark and time across views, no invented mapping over unavailable data, and clip survival during automatic cleanup and source deletion. |
| **P3-M5 — Stops, scheduled starts and templates** | M0 scheduling investigation, M1 itinerary and encrypted persistence | Expand planner and OSRM point support. Add arrived, timed, departed and resumed stop states, then integrate the scheduled time/location gate into the existing trip claim. Reuse the confirmed itinerary for templates and History. | Ordered route previews work in the target deployment. Drive-by, stationary arrival, manual arrival within 1 km, 500 m departure and 1.5 km resume work without new trips or camera changes. Test locked GPS-only start, expired schedules, offline plans and reuse with no inherited schedule. |
| **P3-M6 — GPS-only export, suggestion pilot and release** | M1 trace contract; M2–M5 for end-to-end release tests; M4 bookmarks for the pilot | Deliver GPX and location-free summaries. Benchmark suggestions using reviewed drives. Run migration, resource, deletion and TestFlight checks. | GPX opens in an independent viewer and preserves sections. Summary output contains only agreed metrics and status. Record a go/no-go decision for suggestions and pass all unconditional PRD acceptance cases. |

After the shared contracts are stable, M2, M3 and the itinerary work in M5 can progress independently. GPS-only export can start once the recorded section interface is stable. The platform investigations can run before migration work. Split changes by reviewable feature; fold shared code into the earliest feature that needs it and keep older entry points working while landing follow-ups.

## 3. Integration contracts

| Contract | Where to start | Implementation consequence |
| --- | --- | --- |
| Trip state and start ownership | `TripController`, `TrackingTripController`, `PlannedTripAutomation`, `ActiveSessionViewModel` | One active trip and one durable claim. Schedule, geofence and manual requests share that claim. A stop visit is itinerary state, separate from camera Pause and trip lifecycle. |
| Shared time and media identity | `VideoChunk`, `PlaybackTimeline`, `VideoPlayerViewModel`, `MediaPathResolver` | One canonical trip timestamp maps independently to each available view and recorded fix. Keep deleted, missing and pending artifacts explicit. Legacy chunks map to the existing single view. |
| Local data and migration | `DatabaseManager`, `EncryptedPlannedTrips`, `LocationPayloadCipher`, existing Phase 2 fixtures | Version or add records with legacy defaults. Encrypt new coordinates before persistence using the existing location protection policy. Validate compatibility before any rollback to an earlier binary. |
| Storage and publication | `StorageService`, `CrashRecoveryService`, `VideoEditorService`, `ShareService` | Write temporary output first, then publish a playable artifact with recoverable state. Account for all finalized and pending bytes. Cancel or invalidate work on owner deletion and collect orphans at a known safe point. Preserve independent clips and their provenance. |
| Review and navigation | `DriveReviewCards`, `RouteMapScreen`, `RecordedRouteViewModel`, Summary/History coordinators | Reuse shared display models and route loaders. Use stable IDs for points, visits and moments. Keep maps, trip metrics, media choices and coverage readable independently. |
| Routing | `PlannedTripViewModel`, `OSRMRouteClient`, `PlannedRoute` | OSRM is a planned preview. Pass all waypoints in order, align cap with the deployment and keep actual distance from the recorded trace. Confirmed plans keep working when previews are unavailable. |

## 4. Decisions and release evidence

| Decision | Evidence required before shipping |
| --- | --- |
| Dual-camera device and quality matrix | Validate pair/format eligibility, long-drive resource use, frame and audio sync, single-feed failure, OS interruptions, and combined layout. Set agreed thresholds for sync error, render time, free space and sustained performance. |
| Combined processing and attachment interruption | Keep the PRD candidates under review. Prove two originals survive an interrupted render. Decide combined retry timing and desired behavior when the app closes. Choose clip cap/audio default and whether an interrupted attachment can be kept as a draft. |
| Stop arrival and route size | Tune the automatic stationary confirmation and accuracy on real drives. Preserve the defined 1 km eligibility and 500 m / 1.5 km thresholds. Align app and OSRM waypoint cap before releasing multi-stop previews. |
| Scheduled start | Agree the waiting window, whether to add a reminder, and user-facing text after a missed start. Test eligible and absent runtime on supported physical devices; iOS scheduling offers no exact-time execution guarantee. [Apple background task scheduling](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate) |
| GPS summary format and suggestion activation | Confirm the report format and whitelist of included fields. For suggestions, approve eligible conditions and false/missed-event thresholds from reviewed road evidence. Keep the feature disabled until approved. |

Test deterministic behaviors with the existing `BlackBoxTests` target and shared `BlackBox` scheme. Add the smallest regression cases that cover new data migrations, boundary times, storage cleanup, concurrency races and planner transitions. Validate GPS with trace replay and routing with a stub plus live staging OSRM. On real iPhones, verify camera pairs, background/lock/suspension, long-trip storage and heat, GPS stop thresholds, scheduled execution and upgrade from Phase 2. Record OS version, device, build commit, fixtures and outcome for each release check. Validate TestFlight install and upgrade after meeting the PRD’s required acceptance cases.

## 5. Handoffs

- Start each feature with its guide and the shared contract that affects it. Corresponding source links reference the reviewed branch commit. New names and implementation choices are proposals unless the PRD already specifies them.
- When code ships, make the targeted updates required by `AGENTS.md` to architecture, implementation notes, changelog and decisions. Include commands or device checks actually run. Record bypassed or pending validations and preserve Phase 2 data during rollout or rollback.
- Sources for this plan are the attached PRD, the [reviewed branch commit](https://github.com/BlackBox-Cam/blackbox-ios/commit/cba8f70c6e77d43e1c1db652aa2ad6f07d1a50f0), [architecture](../docs/architecture.md) and [implementation notes](../docs/implementation.md).
