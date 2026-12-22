# BlackBox iOS Phase 3 Product Requirements

**Status** — Draft for product review\
**Date** — 20 December 2026\
**Platform** — BlackBox iOS, iOS 18+\
**Baseline** — Phase 2 and `BlackBox-Cam/blackbox-ios` `develop/main` at `afffd7e`

## 1. Purpose

Phase 3 helps drivers capture the moments that matter and find them again. A video drive can save three synchronized views of the road and cabin. A Trip Only drive can remain GPS-only between the photos or short videos the driver chooses to capture. Drivers can bookmark a moment, find it on the route, save a protected excerpt, plan or reuse a trip with intermediate stops, schedule a start from their current location, and export a GPS-only trip.

## 2. Scope

| Delivery | Feature | Outcome |
| --- | --- | --- |
| Phase 3 | **DUAL-01 — Simultaneous front and rear recording** | Save Rear only, Front only and Combined videos for one dual-camera drive. |
| Phase 3 | **MEDIA-01 — Trip Only captures** | Take a photo or short video explicitly during a GPS-only trip and associate it with the place it was captured. |
| Phase 3 | **REVIEW-01 — Media in trip review** | Find the three views in a video drive and open Trip Only attachments from the summary map or a chronological list. |
| Phase 3 | **EVENT-01 — Manual bookmarks** | Mark a moment during recording or playback and return to it from the trip’s moments list. |
| Phase 3 | **PLAY-01 — Map-synced playback** | Seek to a recorded location from the map and see the corresponding route position during playback. |
| Phase 3 | **CLIP-01 — Protected clips** | Turn a marked moment into an adjustable excerpt and protect the saved clip from automatic cleanup. |
| Phase 3 | **STOPS-01 — Intermediate stops in trip planning** | Plan stops in order, log actual visits and time spent, and resume the itinerary manually or after driving away. |
| Phase 3 | **SCHED-01 — Scheduled trip starts** | Choose a future start date and time when the driver sets the start point with **Use current location**. |
| Phase 3 | **PLAN-01 — Saved trip templates** | Save recurring endpoints, ordered stops, recording mode and automatic start/stop preference. Reuse a previous plan from History. |
| Phase 3 | **EXPORT-01 — GPS-only trip export** | Share a GPX route or a trip summary with an explicit choice about precise route data. |
| Phase 3, subject to road-test approval | **SUGGEST-01 — Suggested incident bookmarks** | Surface possible hard-braking or impact moments for driver review. |

This draft uses the existing manual and planned trip flows as entry points. Phase 2 on-device verification still informs release readiness for those flows. Live Activities remain a separate roadmap item.

## 3. Driver journeys

1. **Capture both views.** A driver selects Dual Camera on a supported iPhone. During the drive they see the road view and the front-camera inset. After Stop, one saved drive presents Rear only, Front only and Combined. They choose the view that shows what they need and play, trim or share it through the existing video tools.
2. **Photograph a landmark.** A driver reaches a landmark during a Trip Only drive and opens **Capture moment**. They take a photo and return to the trip. In Trip Summary, they tap its map pin or thumbnail to reopen the photo.
3. **Record a short incident clip.** A driver opens BlackBox during an active Trip Only drive and captures a short clip of the scene. The trip retains its original start time and GPS history. The clip appears at its own capture time and location in the finished summary.
4. **Recover from an incomplete save.** A driver stops a dual-camera trip while the combined video is still processing. When they return, any saved originals are available and the app shows the state of the combined video and a retry action if needed.
5. **Find and keep a moment.** A driver marks a point in a video drive or adds a bookmark in playback. Later, they open the moment from the map, switch to the view they need, adjust the clip boundaries, and save a protected copy to share.
6. **Repeat a drive.** A driver opens a saved route template or chooses **Use this route again** in History. BlackBox pre-fills the plan so the driver can verify the details, then arm or start as usual.
7. **Share a GPS-only trip.** A driver exports the GPX route for a map app, or shares a summary with time and distance that omits the precise route.
8. **Plan a drive with stops.** A driver adds two stops and previews the full itinerary. When they are stationary near the first stop, BlackBox logs the visit and starts the stop timer. Video recording continues. The driver taps **Resume trip** when ready to leave. If they drive away without tapping, BlackBox records the departure after 500 m and resumes the itinerary after 1.5 km. Trip Summary shows the time spent at each visited stop.
9. **Schedule a departure.** A driver selects **Use current location** for the start, chooses a departure date and time, and confirms the plan. BlackBox can start the trip when the time arrives and it can verify that the driver is still near the saved start. The plan shows whether recording started, is waiting for confirmation, or missed its start window.

## 4. Functional requirements

### DUAL-01 — Simultaneous front and rear recording

- Offer a Dual Camera option for foreground video drives on supported device configurations. Check the front/rear camera pair and supported recording formats before presenting a drive as dual-camera capable. Keep the existing single-camera option available. For an armed drive that starts while BlackBox is locked or backgrounded, use the existing Trip Only start behavior.
- Record front and rear streams simultaneously over the same trip interval. Show both previews and the actual recording state. Align each saved view to the same trip timeline across Pause, Resume and chunk rollover. Keep audio aligned with the video where audio is enabled. Follow the existing location-on-video setting and freshness rules for each saved view.
- A complete dual-camera drive has **three distinct saved videos**. Each can be played and exported on its own.

| Saved video | Contents |
| --- | --- |
| **Rear only** | Full-frame rear-camera footage. |
| **Front only** | Full-frame front-camera footage. |
| **Combined** | Synchronized front and rear footage in a single view. The proposed layout is rear full-frame with the front view in an inset. |

- The proposed delivery approach is to record the two camera originals during the drive and automatically render the combined video after Stop. Show the combined view as processing until it is playable. A completed render must result in a retained video. An interrupted render must be recoverable and retrying it must yield one combined output for the drive.
- If one feed becomes unavailable because of an interruption, system pressure or a capture error, show which feed is still recording. Preserve all usable footage and any gaps on the shared timeline. A missing camera stream must be clearly identified when the driver reviews that part of the trip. If capture needs to stop, use the existing recoverable trip save behavior.
- Measure the storage cost of both originals, the combined result and temporary rendering files. If space becomes insufficient at Stop or during rendering, preserve usable originals, show the incomplete state, and offer a retry after space is freed.

### MEDIA-01 — Capture a moment during a Trip Only drive

- Provide a **Capture moment** action during an active, foreground Trip Only drive. Offer **Photo** and **Short video**. Camera use begins when the driver chooses to add media. GPS tracking continues through opening and closing the camera, recording, preview and save. Returning from the camera returns to the same active trip.
- Support capture, review, save and discard. Show elapsed clip time and a visible stop control. Set a short-video duration cap before release. A 30-second cap is proposed for the first device trial. Photos use camera permission. Request microphone permission only if the driver enables audio for the clip. A denied camera or microphone request must leave the ongoing trip usable. A silent short clip is available when the microphone is unavailable or off.
- Link each saved attachment to the active trip and its capture timestamp. For clips, use the start timestamp and the location valid at that time. Associate a reliable timestamped GPS fix, or save the attachment with its timestamp and an unplaced state when a reliable fix was unavailable. In review, let the driver place an unplaced attachment on a recorded point and identify it as manually placed.
- Capture is available when the driver explicitly opens the camera from the trip screen. A locked or background GPS-only start continues tracking until the driver opens the app and chooses to capture. Show the state of an attachment if capture or save is interrupted by app backgrounding, a trip ending, storage exhaustion or a media error. Retain already saved attachments and keep trip data available.
- This draft covers photos and short videos taken in BlackBox during the trip. Selecting existing media and adding it after a trip is an open scope decision.

### REVIEW-01 — Review and manage trip media

- Keep one History entry per drive. For a dual-camera drive, show Rear only, Front only and Combined as view choices within that entry, with clear availability states. If a complete drive is switching between views, use the same trip timestamp so the viewer can compare both camera angles. Surface a gap or unavailable state when the requested view has no footage at that timestamp.
- In a Trip Only summary, show attachments as map pins where coordinates are available and as time-ordered thumbnails. Tapping a pin opens the attachment. Tapping a thumbnail highlights the corresponding location and opens the media on demand. Unplaced attachments stay visible in the timeline. Recover and reopen the same trip from History with the same attachments and locations. Multiple moments at one place must remain individually accessible.
- Keep the route and distance available separately from media availability. Trip Only attachments are intermittent captures. They appear in trip review as attachments and do not change the trip’s recording mode or duration.
- Support deleting an individual attachment without deleting the trip or its other media. Deleting the trip removes its original and combined recordings, attachments, locations and private thumbnails stored for it. Independently saved clips follow their own deletion rules in CLIP-01. Include the new media in storage totals and make cleanup behavior visible in the storage settings.

### EVENT-01 — Manual bookmarks

- Offer **Mark moment** during a video drive and during playback. A bookmark points to a trip timestamp. Associate the recorded location where the trace supports it. Keep the bookmark in the moments list if the location is unavailable.
- Show bookmarks in chronological order and on the map when located. Tapping a bookmark seeks to its timestamp in the selected camera view. If that view has a gap, show the gap and offer any other available view at that time. Preserve bookmarks across Pause, Resume, chunk rollover and reopening. A driver can remove a bookmark independently of its footage and any saved clips.
- Associate Trip Only captures with the same trip timeline. Show captures as attachments and video bookmarks as timestamps, with distinct symbols and actions in the shared review.

### PLAY-01 — Map-synced playback

- For recorded video drives with route data, let the driver tap a recorded point or a supported segment on the map to seek to the associated playback time. Show the current playback position on the map when the trace supports it. Keep the trip time aligned when switching camera views, including after seek, pause or chunk rollover.
- Use the recorded route and media timestamps as the source of the map/video association. If the selected time or map segment falls within a GPS gap, interruption or missing camera footage, state what is unavailable and keep ordinary playback and the route independently reviewable. Clearly distinguish a legacy trip with sparse checkpoints.

### CLIP-01 — Create and protect a saved clip

- From a bookmark, offer an adjustable clip range around the moment. The proposed starting range is **30 seconds before and 15 seconds after**, limited to available footage. Use the existing trim controls and show any gap in the selected view. In a dual-camera drive, let the driver choose Rear only, Front only or Combined. The saved clip includes the selected view and continues to play after the source trip is cleaned up.
- Let the driver protect a saved clip from automatic cleanup and remove that protection later. Show protected items in the clip view and their use of storage. Let the driver explicitly delete a protected clip. When protected items take up most of the available space, surface the storage condition and available cleanup choices. Deleting the source trip preserves independently saved clips and follows the existing media provenance rules.
- Keep the existing source and any needed footage intact until a clip save succeeds or is discarded. After success, expose the saved clip through the standard share flow. A retry after failure must produce one saved clip per save attempt.

### STOPS-01 — Intermediate stops in trip planning

- Allow zero or more intermediate stops between the start and final destination. Use the existing place search, pin and current-location options to pick a stop. While preparing the plan, let the driver add, replace, remove and reorder stops. Display the start, numbered stops and final destination in travel order. Existing two-point plans open with an empty stop list.
- Use the selected order for the OSRM Route preview. Show the start, each stop and the destination on the map, with the planned distance and estimated driving time across all legs. After a change to any point or its order, update the preview so the route and totals correspond to the current itinerary. If the preview is unavailable, keep the confirmed itinerary usable with the existing offline arm and manual start behavior.
- Confirm automatic arrival at a planned intermediate stop only after a reliable location fix places the driver near the stop and the driver has remained stationary for the required period. Passing through the area while moving leaves the stop unvisited. The driver can also select an unvisited planned stop and tap **I’ve arrived** when a reliable fix places them **within 1 km of its planned location in any direction**. Manual arrival can confirm the stop before the automatic stationary check completes.
- On confirmed arrival, log the visit, save the arrival time and observed location, start the stop timer, and show **At stop** with a **Resume trip** action. Keep GPS tracking active and continue any video already recording. The timer records a visit as part of the existing drive. Trip Only capture of a photo or short video remains an explicit action under MEDIA-01.
- **Resume trip** advances the itinerary manually. If departure has yet to be recorded, use the tap time to end the stop timer. If BlackBox already recorded departure, retain that time and the resulting stop duration. When the driver leaves without tapping, use the first reliable fix **at least 500 m from the observed arrival location** to record the detected departure time and close the timer. Keep the itinerary waiting for Resume until a manual tap or a reliable fix **at least 1.5 km from the observed arrival location**, which automatically resumes it. Use straight-line distance from the observed arrival location for both thresholds. If the first usable fix after a GPS gap is beyond both thresholds, record the observed departure and resume once using the available evidence.
- Apply each arrival, departure and resume transition once per visit, including after repeated location updates or app recovery. Resume progresses the itinerary without starting a new trip or changing the selected recording mode. A visit can end through the driver's **Stop trip** action. When this happens before departure is recorded, close the timer at trip end and show that the trip ended at the stop.
- The start point can still trigger an armed trip, including a locked GPS-only start. A scheduled trip also follows SCHED-01. The final destination remains the automatic trip-end trigger when enabled. An intermediate visit does not end the trip. The driver can skip an intermediate stop and finish at the destination.
- Show the original planned stop order in Trip Summary and History. For each visited stop, display the arrival time, departure or trip-end time and duration. Distinguish confirmed visits from planned stops without a visit. Keep actual route and distance based on the recorded GPS trace. The GPX export continues to represent that trace.

### SCHED-01 — Scheduled trip starts

- Offer **Schedule start** only when the driver explicitly selects **Use current location** as the trip start and BlackBox obtains a reliable fix. Save that coordinate as the origin for this plan. Starts picked from search, placed on the map, copied from History or loaded from a template use the ordinary planner until the driver selects **Use current location** again. Choosing current location for a stop or destination has no effect on scheduling eligibility.
- Let the driver select and confirm a future date and time for this trip. Show the saved origin, scheduled time and time zone, and what can happen while the phone is locked. Let the driver change the time or cancel the schedule before the trip starts. If the start is replaced with a search result or pin, clear the schedule and explain why in the planner. Re-selecting current location refreshes the saved origin and requires reconfirmation of the schedule. Edits and cancellation supersede any earlier trigger.
- Treat the scheduled time as the earliest automatic start. If BlackBox receives eligible runtime within the allowed start window, require a fresh location fix near the saved origin, suitable location authorization and no other active trip. Use the shared trip controller to start once. Foreground starts follow the requested recording mode. An eligible locked or background start follows Phase 2 and records GPS only. Store the actual start time separately from the scheduled time. An explicit **Start now** consumes the schedule and opens the same trip once.
- Show when a schedule is waiting for location or execution, or when its start window has expired. A missed start stays available for manual start or rescheduling. Automatic recording starts only after the required time and location checks pass. iOS background execution may arrive later than the scheduled time or outside the start window. Confirm actual behavior on-device. A local reminder can be considered as a fallback, with its own permission and clear copy that distinguishes a reminder from an active recording.
- Retain the confirmed stops and destination. When automatic completion is enabled, only arrival at the final destination ends the trip. Persist the one-time schedule and its state across reopening. Template reuse or **Use this route again** starts without a scheduled time.

### PLAN-01 — Saved trip templates

- Let the driver save a confirmed trip plan as a named template with start, ordered intermediate stops, destination, requested recording mode, and automatic start/stop preference. Provide a **Use this route again** action on a completed drive with a usable plan. The driver can choose a template or reuse a prior plan, then view and edit the pre-filled itinerary before using the existing arm or start flow.
- Saving or opening a template prepares a plan. The driver arms or starts it explicitly. Schedule times are per trip. To schedule a reused plan, the driver selects **Use current location** again and confirms a new time. Editing a saved template affects future uses. Previously recorded trips keep their original plan details. Let the driver rename or delete a template independently of trip history.
- Reused plans follow the same preview, permission, start and arrival behavior as new plans. When online, refreshing the preview uses all selected points in order. A missing preview still allows offline arming or manual start with a confirmed itinerary.

### EXPORT-01 — GPS-only trip export

- Offer two exports from Trip Only Summary and History. **GPX route** exports the available recorded trace in chronological order, preserving timestamps and separate trace sections at pauses or known gaps. **Trip summary** exports readable trip metrics, recording mode and coverage status without precise coordinates or route geometry.
- Before sharing GPX, show that the file contains precise locations and capture times. Keep planned directions separate from the exported recorded trace. GPS-only attachments are managed and shared individually through the media view. When there are too few fixes for a meaningful route, show the coverage state and keep the summary export available.
- Use the existing share/export flow. Exporting a trip must preserve its stored route, attachments and source history. An interrupted or cancelled export can be retried without duplicating stored trip media.

### SUGGEST-01 — Suggested incident bookmarks

- Evaluate on-device hard-braking or impact signals as candidates for a bookmark during an active video drive. Show them as **suggested moments** in trip review with the time and available location. Drivers can keep or dismiss a suggestion. Confirmed suggestions use the same playback and clip workflow as manual bookmarks. When enough footage is unavailable, show the incomplete coverage.
- Measure usefulness and false positives on representative drives with potholes, speed bumps, hard stops, loose mounts and ordinary driving. Set thresholds and eligible conditions based on the results. Keep the capability gated until the road-test evidence meets the release threshold. Treat suggestions as a review aid and preserve manual bookmarks at all times.

## 5. Data, privacy and compatibility

| Area | Requirement |
| --- | --- |
| Trip identity | One trip owns the shared timeline, route and optional related media. A video identifies its role as rear, front or combined. A photo or short clip has its own capture time, placement state and type. Bookmarks retain their trip timestamp and distinguish manual, suggested and confirmed sources. A scheduled plan stores its chosen instant, time zone and state separately from the actual recording start. |
| Stop visits | Store the planned stop identifier, observed arrival location, arrival time, departure or trip-end time, elapsed stop duration and itinerary resume state. Distinguish manual and detected transitions. Persist the open visit so the stop timer can be reconstructed after reopening. |
| Location | Apply the Phase 2 at-rest location protection rules to attachment and bookmark coordinates, planned and saved template endpoints and stops, observed stop visit locations, manually selected points and cached map data. Use the location-sharing notice for GPX exports and media that include location in pixels or metadata. |
| Permissions | Ask for camera and microphone access at the feature entry points that need them. Trip Only recording stays available when media access is denied. A camera permission change during a drive must leave existing GPS and saved media intact. |
| Sharing | A driver selects the intended camera view, attachment or route/summary export. Show when an output includes cabin footage, audio or precise location. Store trip media locally and use the existing share flow for user-requested exports. |
| Compatibility | Existing single-camera and Trip Only sessions must remain readable. Continue using the original trip mode, location settings and video provenance for each record. Existing plans without stored stops or a schedule open with an empty stop list or no schedule, as applicable. The upgrade must preserve existing saved clips, media and GPS history. Sparse older traces keep their existing coverage labels. |
| Storage | Include all new saved media in storage totals. Protect clips explicitly selected by the driver from automatic cleanup. Preserve independently saved copies when the original drive is deleted. Remove transient processing and export files when no longer needed. |
| Recovery | Store enough state to distinguish saved, processing, failed or unavailable media. On reopen or retry, preserve existing playable outputs and reconcile unfinished work without duplicate videos or attachments. |

## 6. Release acceptance

| Test | Pass condition |
| --- | --- |
| Three saved views | Record both cameras during a drive that spans a chunk rollover and a pause. Reopen one History entry with Rear only, Front only and Combined. Play and export each view independently. Confirm the same event appears at the same point in each view, with synchronized audio when enabled. |
| Device support and sustained capture | Verify eligibility, orientation, frame drops, audio sync, heat, battery and storage on representative supported iPhones. On an unsupported or interrupted configuration, the app presents the correct mode and preserves playable footage. |
| Combined rendering failure | Interrupt or exhaust storage during rendering. Reopen the trip and play the available originals. Retry and verify one combined result with the correct duration, layout and location overlay. |
| Capture during Trip Only | Capture a photo and a short video in one drive, then cancel a third capture. Verify the requested media are attached, the trip retains the same start time and route, and GPS continues during the camera flow. Confirm a silent clip flows through save and review. |
| Location and summary | Capture at two separate points and once during a GPS gap. Summary pins and thumbnails open the expected media. The GPS-gap attachment is visible by time and can be manually placed. On reopen, each item keeps the correct trip and location status. |
| Denial, background and interruption | Deny camera or microphone access, lock the phone, and test an armed GPS-only start. Confirm tracking continues where Phase 2 supports it, capture requires a foreground user action, and a trip ending during a capture has the agreed save or discard behavior. |
| Bookmarks and sync | Mark a moment during capture and another during playback. Reopen the trip, seek from the map and from the moments list, and switch all available views. Verify the expected timestamp, movement of the recorded map marker, missing footage and GPS-gap states, and bookmark deletion without deleting media. |
| Clip protection | Trim an excerpt from a selected camera view. Protect the result, exercise automatic cleanup under storage pressure, and verify it stays playable. Remove protection and verify it becomes eligible under the existing cleanup policy. Delete the source trip and check the independently saved clip still plays with stable provenance. |
| Intermediate stop planning | Add, edit, remove and reorder stops. Verify the map, planned distance and duration follow the latest order. Arm with the preview unavailable. Skip a stop and finish at the final destination. Confirm History shows the saved itinerary and actual route as distinct and that a two-point plan still works. |
| Stop arrival and dwell | Drive through a stop area without stopping, then remain stationary nearby and verify one arrival and timer start. Check in manually within 1 km from different directions and verify the action is unavailable beyond 1 km. Reopen the trip and verify the visit timer and entry are preserved. Confirm GPS and any running video continue across the stop. |
| Stop departure and resume | Resume manually before 500 m and verify the tap sets departure. In another visit, leave without tapping and verify that at 500 m the stop duration closes while the itinerary still waits. At 1.5 km verify one automatic resume. Include a manual check-in away from the planned pin to prove both thresholds use the observed arrival location. Test manual Resume between the thresholds, a GPS gap covering both thresholds, and ending the trip from the stop. Verify Summary and History preserve the arrival, departure and duration. |
| Scheduled starts | Verify **Schedule start** appears for a reliable **Use current location** start and is unavailable for searched, pinned or copied origins. Verify no automatic start before the selected time or from outside the start area. On real iPhones, test an eligible foreground start, a locked start with available background runtime, and a missed start after the window. Verify edit, cancel, time-zone display, denied location permission, manual Start now and no duplicate trip if two triggers arrive together. |
| Saved templates | Save a template with stops, reopen the app and confirm it pre-fills the original stop order. Rename and delete the template without changing recorded history. Reuse a previous drive’s itinerary. Test explicit arming, foreground and locked behavior, and using the template with the preview unavailable. |
| GPS-only export | Export a trip with a pause or GPS gap as GPX. Open it in a compatible viewer to verify coordinates, timestamps and separate sections. Export the summary and inspect the output for the expected metrics and absence of precise coordinates or geometry. Cancel and retry an export. |
| Suggested incidents | Compare suggestions against independently reviewed drive events and record missed events, false positives and coverage. Verify keep and dismiss actions. Enable the feature for release only after the agreed road-test threshold is met. |
| Storage and upgrade | Check all three videos, attachment files, protected clips and processing space in storage totals. Verify deletion, recovery after interruption, and reopening a Phase 2 drive after upgrading. |

## 7. Proposed delivery sequence

1. **Prove dual capture on-device.** Test supported camera pairs and recording presets. Measure real-device heat, power, timing and available storage. Decide which configurations qualify for release.
2. **Save and review all three outputs.** Implement synchronized originals, the combined result, recovery, the view selector and export. Verify that playback seeks across chunk boundaries for each view.
3. **Add Trip Only attachments.** Wire foreground capture and permissions into the existing tracking flow. Persist capture-time location and render the list and map pins in Summary and History. Exercise weak GPS, media denial and automatic trip stop.
4. **Add bookmarks, map playback and protected clips.** Build on the shared trip timeline and route. Verify view switching and clip protection at the storage limit.
5. **Add intermediate stops, scheduled starts, saved templates and GPS-only exports.** Update the planner and OSRM deployment to accept ordered waypoints. Add stop arrival, timing, departure and resume to the active trip flow. Add the scheduled time and location check to the shared start flow and verify the locked and missed-start cases on-device. Verify template reuse, offline arming, automatic completion at the final destination, GPX boundaries and summary privacy.
6. **Evaluate incident suggestions and validate release.** Run the real-device and road tests, confirm storage budgets and decide whether to enable automatic suggestions based on the results.

## 8. Decisions to confirm

| Decision | Proposed starting point |
| --- | --- |
| Combined view | Rear full-frame with a front inset. Save automatically after Stop. Set expected rendering time and behavior when the app is closed before it finishes. |
| Capture formats | Select quality settings and recording limits from tests on real devices, including sustained recording and a feed dropping mid-trip. |
| Trip Only clip length | Use 30 seconds for initial testing. Confirm the released duration limit and audio default. |
| Trip ends during attachment capture | End the GPS trip on its normal trigger and preserve the captured portion as a draft when recoverable. Ask the driver to keep or discard it when they return. Confirm this behavior before implementation. |
| Existing media | Decide whether to include the photo library and post-trip attachment editing in a later release. |
| Bookmark excerpt | Start with 30 seconds before and 15 seconds after a bookmark and verify that the default works across chunk boundaries and gaps. |
| Stop limit | Set the supported itinerary size and make the app’s limit match the deployed OSRM Route endpoint. Count the start and destination as part of that limit. |
| Automatic stop arrival | Tune the stop-area radius, location accuracy and stationary confirmation period on real drives. Include passing traffic, congestion and nearby stops in the device tests. |
| Scheduled start window | Confirm how long BlackBox should wait after the chosen time for eligible runtime and a fresh location fix. Reuse the existing start-area confirmation policy and decide whether to offer an optional reminder for times when iOS cannot launch recording. |
| Trip summary export | Choose the share format and layout. Include metrics and coverage status. Keep precise locations and route geometry in the separate GPX export. |
| Incident suggestions | Set the operating thresholds, supported conditions and pass criteria for missed and false suggestions after representative drive testing. |

## References

- [BlackBox Phase 2 PRD](https://github.com/BlackBox-Cam/blackbox-ios/blob/afffd7ef916b0d7c32726ec8f9466a0feb8b0b22/files/BlackBox_PRD_Phase2.md)
- [BlackBox implementation notes](https://github.com/BlackBox-Cam/blackbox-ios/blob/afffd7ef916b0d7c32726ec8f9466a0feb8b0b22/docs/implementation.md)
- [Apple AVFoundation multicamera capture sample](https://developer.apple.com/documentation/avfoundation/avmulticampip-capturing-from-multiple-cameras)
- [Apple background task scheduling](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate)
