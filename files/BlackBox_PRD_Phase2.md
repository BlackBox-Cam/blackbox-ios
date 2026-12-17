# BlackBox iOS Phase 2 Product Requirements

**Status** — Product decisions confirmed\
**Date** — 17 December 2026\
**Platform** — BlackBox iOS, iOS 18+\
**Baseline** — `BlackBox-Cam/blackbox-ios` on `develop/main`

## 1. Purpose

Phase 2 lets drivers review their recorded route on a map and see how far they travelled. BlackBox calculates driven distance from a filtered GPS trace on the device and can refine supported sections with road matching after the trip. It burns the place name and coordinates into video and offers a mode that captures the same trip data without using the camera or microphone. Drivers can set a start and end point to let BlackBox start and stop a planned trip automatically.

The first release targets the existing BlackBox iOS audience. Route planning covers selection of a start and end point and a preview of the suggested route and distance when available. Encryption of stored location data is required before Phase 2 ships.

## 2. Phase 1 baseline

- A drive is saved locally with session metadata, GPS checkpoints and independent MP4 chunks. History and Session Summary are the existing ways to reopen or review it.
- Keep the existing **60-second GPS checkpoints**. Phase 2 adds a denser GPS trace for plotting the route and calculating distance in both recording modes.
- The active recording view already sums distances between accepted GPS fixes. The saved summary recomputes distance from the coarser stored points. Curves, turns and gaps can therefore produce different live and final values.
- The existing recording pipeline burns the timestamp and speed into footage. Any location information burned into a frame travels with that frame through trimming, merging, sharing and export.

## 3. Driver journeys

| Journey | Expected result |
| --- | --- |
| Review a recorded drive | Open Session Summary or History detail. See the recorded path, start and end, distance and any GPS coverage gaps. |
| Record a drive with location on the video | Start a video drive. The footage includes the place name and latitude/longitude associated with its capture time wherever the location is known. |
| Record a trip without audio or video | Select the mode without media. Open the finished trip in History to review its times, speeds, GPS points, map and distance. |
| Set a start and end point | Confirm both points and review the suggested route and its estimated distance when available. Arm the trip and start manually, or let BlackBox start near the selected start point. BlackBox stops the trip on arrival. An automatic background start records trip data without media. |

## 4. Functional requirements

### MAP-01 — Recorded trip map

- Session Summary and History detail must offer a map for a trip with usable location data. Fit the initial view to the recorded path and allow pan and zoom. Show distinct markers for the first and last trusted recorded fixes. A trip with one trusted fix shows one marker.
- Plot the filtered GPS trace in recording order. Use a path line for contiguous sections and separate the line across pauses and unresolved gaps. Where road matching refines the route, plot the same accepted road geometry used for distance. Keep the underlying fixes inspectable and identify reconstructed geometry as estimated. Use a distinct style for a planned route preview if both routes appear together.
- Make recorded points inspectable so the driver can see the time and available speed, coordinates or place label. Use an explicit unavailable or partial-coverage state when a trip has too few fixes, or map tiles fail to load. Keep trip metrics accessible when the map cannot load.
- Legacy trips can display their existing checkpoints with a lower-detail label. Leave historically stored distance intact unless reprocessing is explicitly approved. Do not present inferred paths between old checkpoints as verified travel.

### DIST-01 — Distance travelled

- Measure the path covered during recorded portions of the trip. Count travelled turns, detours and loops. Keep any planned-route distance distinct from recorded-trip distance. A round trip ending near its origin can still have substantial travelled distance.
- In both modes, aim to retain a usable GPS fix every **2–5 seconds while moving**, subject to fix availability and device testing. Keep useful points around turns and when movement stops or resumes. Skip repetitive stationary fixes. Retain timestamps and quality information for route reconstruction and speed review.
- Calculate the live estimate and the initial saved distance on-device from consecutive accepted fixes. Filter stationary drift, invalid fixes and implausible jumps. Start a new section after a pause or unresolved GPS gap. Show partial coverage when a section cannot be measured, and “Unavailable” when the evidence is too sparse for a meaningful total. The recorded route and distance are available at Stop without a directions or road-matching response.
- Use **OSRM Match** for post-trip refinement where device tests show it improves the recorded route or distance. Apply matched road distance only to sections supported by the trace. Keep the filtered GPS result for ambiguous, unmatched or offline sections. Count each section once, including across processing batches and recovery. Apply any refined distance and its corresponding map geometry consistently in Summary and History.

### VID-01 — Location information on video

- Burn a human-readable place name, latitude and longitude into all video recorded in Phase 2 alongside the existing timestamp and speed. The place name must correspond to the displayed coordinates. Place the fields within the existing landscape overlay with readable sizing and contrast.
- Associate the overlay with capture time. Use the latest accepted fix within the agreed freshness window. A road or locality lookup must run independently of frame writing and must not block recording. When the name is pending or unavailable, keep showing any fresh coordinates and use an explicit unavailable label for the name. When the fix is stale, suppress or mark the coordinates as stale instead of presenting them as current.
- Keep the overlay across chunk rotation, trim, merge, share and export. Tell drivers that the place name and coordinates are part of the video before they record or share it. The overlay reflects each source segment’s capture time and location after editing.
- Use a bounded update cadence for displayed text and place lookup. Preserve video continuity and audio sync across changes, missing fixes and offline operation. Earlier footage remains playable and editable after the upgrade.

### REC-01 — Recording without video or audio

- Offer the mode alongside standard Video recording before the trip begins. The driver must be able to complete the trip without camera or microphone permission. Starting this mode must not open either capture session, use either sensor or create audio/video files.
- Save the same non-media trip data as a video drive, including actual start and end times, GPS points, recorded route, distance, speed information, coverage status and any planned endpoints. Show current speed and recording state while active. Use the existing speed-unit preference. Show speed as unavailable when it cannot be determined.
- Support manual Stop and the agreed pause/resume semantics. Retain what was saved before an interruption or unexpected termination and indicate when the recovered record is incomplete. Report permission and device-state limitations to the driver. Verify background and screen-lock behaviour on devices before promising uninterrupted tracking.
- Show the trip in History and Summary with the same map, speed and distance review as a video drive. Apply the same coverage and deletion rules. Media actions are available for trips that have media.

### ROUTE-01 — Planned start and end points

- Let the driver choose and confirm the start and end before travel. The proposed controls are place search, dropping a pin, and using the current location when a suitable fix is available. Let the driver swap, change or clear the selections before starting or arming. Show which point starts and which point ends the trip.
- Use **OSRM Route** to preview the suggested driving route and planned distance between the selected endpoints. Keep the preview and distance separate from the recorded route and driven distance. Drivers can arm or record a trip with confirmed endpoints while the preview is unavailable.
- Preserve the existing quick-start path for unplanned trips. For planned trips, distinguish the configured places from the actual trip start and stop timestamps and positions. The planned route may differ from what the driver travels. A deviation must not rewrite the recorded path or distance.
- Once the trip is armed, the driver can start it manually. If it is still armed when BlackBox detects a reliable approach to the selected start point, start it automatically. A manual start before reaching that point uses the same planned trip and destination. Reaching the start point again cannot create a second trip.
- For a foreground automatic start, use the recording mode selected by the driver. For an automatic start while the app is in the background, including while the screen is locked, start in the mode without audio or video. Explain this behaviour before arming and show the actual mode when the driver returns to the app. A trip that starts without media continues in that mode when the app returns to the foreground.
- Stop the active planned trip automatically on reliable arrival at the end point, including when it was started manually or is tracking in the background. Also provide manual Stop and allow the driver to cancel before the trip starts. An uncertain fix or repeated boundary crossings must not start or stop a trip prematurely. Define and test behaviour for denied permission, route deviation and arrival after a GPS outage. Validate device-state limitations on supported iPhones before release.

## 5. Data, privacy and permissions

| Data | Requirement |
| --- | --- |
| Trip record | Store the actual trip mode, start/end times, status and speed summary. For planned trips, retain the selected endpoints and whether the trip started and stopped manually or automatically. Use an explicit distance-availability state so missing data is distinguishable from a genuine zero-distance trip. |
| Route data | In both modes, store accepted trace fixes in compact, encrypted batches associated with the trip in SQLite. Associate each batch with the trip once. Keep timestamps, coordinates, speed, GPS accuracy and enough information to reconstruct the section boundaries, gaps and any matched geometry. Keep planned points separate from measured fixes. |
| Trace durability | Persist batches periodically during the trip and flush pending accepted fixes on Pause and Stop. Recover committed batches in order after interruption and avoid double-counting. Deleting a trip removes its batches and derived route data stored solely for that trip. |
| Media and overlay | Newly recorded Phase 2 video carries the burned-in location overlay through playback and export. Existing drives and clips remain readable with their original footage and metadata. |
| Permissions | Request location when needed to track speed, save the route, or evaluate selected points. Ask for camera and microphone access only in flows that use them. A delayed or revoked location permission must produce clear disabled or partial states. |
| Retention and sharing | Deleting a trip removes its associated route, telemetry and planned-point data stored solely for that trip. Explain that files already shared remain with their recipients. Disclose any coordinates sent to routing, road-matching, map or place lookup services before release. Keep trip recording and the GPS distance estimate usable if those services are unavailable. |
| Encryption | Encrypt stored location data before Phase 2 ships. Cover new and existing GPS records, planned endpoints, and persisted route geometry or location labels derived from them, including local copies used for recovery and caching. Verify the migration from Phase 1, recovery after an interrupted migration, access after reopening, and deletion. If location data is unavailable or cannot be decrypted, preserve the existing trip and report the problem. Burned-in location remains visible in videos the driver shares. |

## 6. Release acceptance

| Test | Pass condition |
| --- | --- |
| Route review | A completed drive can be reopened from Summary and History. Recorded start and end markers match the first and last trusted fixes. A pause or simulated GPS outage produces separate visible sections. |
| Distance | With connectivity disabled, record a curved drive and a loop or detour and verify that the route and distance are available at Stop. Compare the filtered GPS and OSRM Match results against an agreed distance reference and the roads actually driven. Verify partial coverage, stationary drift and single counting across adjacent batches. |
| Video overlay | Cross several locations and a chunk boundary. Confirm that coordinates and the place name are visible in the saved frames and agree with capture time. Simulate a place lookup failure and GPS outage. Trim, merge and export the footage and confirm the overlay remains visible in media played outside BlackBox. |
| Recording without media | With camera and microphone permissions denied, complete and reopen a trip with its times, speed metrics, recorded GPS points, route and distance. Verify that there were no camera or microphone accesses and no media files or media-only actions. |
| Planned endpoints | Verify that the OSRM preview shows a planned route and distance, both distinct from a drive that detours. Arm and record a trip with the preview unavailable. Start one armed trip manually and another automatically in the foreground. Verify that automatic start in the background or while locked produces a trip without media and retains the full trip record. Verify automatic Stop on reliable arrival, manual cancellation and Stop, repeated crossings, pass-by cases and weak GPS. |
| Recovery and upgrades | Upgrade from an existing Phase 1 database. Old drives, files and clips remain accessible. Kill the app mid-trip and verify recovery from durable data, no duplicate sections, and an incomplete status when appropriate. |
| Encryption | Verify that stored Phase 1 and Phase 2 location data is encrypted after upgrade, including database and derived route storage. Confirm that normal review, deletion, app reopening and interrupted migration recovery work before distribution. |
| Database growth | Measure location-related storage growth over 10 hours of mixed driving, including stationary periods and trips without media. Measure the SQLite database, write-ahead log and any route storage outside the database. Confirm the agreed storage budget and verify that the compact batches preserve turns, stop and restart points, speed review and GPS gaps. |
| Usability and resource use | Confirm endpoint setup is usable before departure. During driving, status and Stop stay easy to find. Benchmark one representative long drive in both modes against the Phase 1 performance baseline and confirm the agreed battery, storage and media-continuity budgets. |

## 7. Delivery order

1. **Trip and telemetry foundation.** Establish trip modes, denser GPS capture, encrypted batch storage and recovery, permission handling, and the location encryption migration. Confirm that the shared Pause behaviour works as Phase 2 expects.
2. **Map and driven distance.** Deliver on-device distance, the recorded route and coverage states in Summary and History. Benchmark OSRM Match and apply it to sections where it improves the result.
3. **Recording without media and planned endpoints.** Apply the common session lifecycle to both modes. Implement manual and automatic start, background start without media and automatic stop on arrival. Test interruption recovery.
4. **Video location and release checks.** Add and validate the burned-in overlay through editing and export. Verify place-name fallback, distance accuracy, device behaviour and encryption before distribution.

## 8. Parameters for design and device testing

- **Endpoint triggers.** Set the start and arrival radii, necessary fix accuracy, time inside the arrival area and re-arm rules. Test across nearby parallel roads, traffic stops and unreliable GPS.
- **Distance and retention.** Tune the 2–5-second moving trace target, batch flush interval, road-match confidence, tolerated gap length, numeric distance accuracy and storage and battery budgets on representative drives. A continuous hour at the proposed cadence yields about 720–1,800 fixes. At an illustrative 16–24 bytes per fix in a compact encoding, that is roughly 12–43 KB per hour before database, encryption and derived-route overhead. Use the device benchmark for the release budget.
- **Video labels.** Set fix freshness, coordinate precision and place-name granularity. A road or nearby place with locality as fallback is the proposed display order.
- **Encryption.** Define the storage design, key lifecycle and migration verification for historical and newly stored location. Distribution depends on passing the encryption release checks in §6.

## 9. References

- [BlackBox Phase 1 PRD](https://github.com/BlackBox-Cam/blackbox-ios/blob/develop/main/files/BlackBox_PRD_Phase1.md)
- [BlackBox architecture and session data model](https://github.com/BlackBox-Cam/blackbox-ios/blob/develop/main/docs/architecture.md#6-data-model)
- [Current GPS checkpoints, live distance and saved distance](https://github.com/BlackBox-Cam/blackbox-ios/blob/develop/main/BlackBox/Features/Recording/ActiveSessionViewModel.swift#L1027)
- [Current video overlay renderer](https://github.com/BlackBox-Cam/blackbox-ios/blob/develop/main/BlackBox/Services/HUDOverlayRenderer.swift)
- [OSRM Route and Match API](https://project-osrm.org/docs/v5.24.0/api/)
