# BlackBox iOS Phase 3 Product Requirements

**Status** — Final product requirements  
**Date** — 22 December 2026  
**Platform** — BlackBox iOS, iOS 18+  
**Baseline** — Phase 2 and `BlackBox-Cam/blackbox-ios` `develop/main` at `afffd7e`

## 1. Purpose

Phase 3 helps drivers capture the moments that matter and find them again. A video drive can save three synchronized views of the road and cabin. A Trip Only drive can remain GPS-only between the photos or short videos the driver chooses to capture. Drivers can bookmark a moment, find it on the route, save a protected excerpt, plan or reuse a trip with intermediate stops, schedule trips from any confirmed start point, and share a GPS-only trip as a summary image or GPX file.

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
| Phase 3 | **SCHED-01 — Scheduled trip starts** | Schedule multiple trips per day from any confirmed origin. Handle early arrivals and missed starts and send reminders and recording notifications. |
| Phase 3 | **PLAN-01 — Saved trip templates** | Save recurring endpoints, ordered stops, recording mode and automatic start/stop preference. Reuse a previous plan from History. |
| Phase 3 | **EXPORT-01 — GPS-only trip export** | Share a GPX route or a summary image with the route taken, trip metrics and speed statistics. |
| Phase 3, subject to road-test approval | **SUGGEST-01 — Suggested incident bookmarks** | Surface possible hard-braking or impact moments for driver review. |

Phase 3 uses the existing manual and planned trip flows as entry points. Phase 2 on-device verification still informs release readiness for those flows. Live Activities remain a separate roadmap item.

## 3. Driver journeys

1. **Capture both views.** A driver selects Dual Camera on a supported iPhone. During the drive they see the road view and the front-camera inset. After Stop, one saved drive presents Rear only, Front only and Combined. They choose the view that shows what they need and play, trim or share it through the existing video tools.
2. **Photograph a landmark.** A driver reaches a landmark during a Trip Only drive and opens **Capture moment**. They take a photo and return to the trip. In Trip Summary, they tap its map pin or thumbnail to reopen the photo.
3. **Record a short incident clip.** A driver opens BlackBox during an active Trip Only drive and captures a short clip of the scene. The trip retains its original start time and GPS history. The clip appears at its own capture time and location in the finished summary.
4. **Recover from an incomplete save.** A driver stops a dual-camera trip while the combined video is still processing. When they return, any saved originals are available and the app shows the state of the combined video and a retry action if needed.
5. **Find and keep a moment.** A driver marks a point in a video drive or adds a bookmark in playback. Later, they open the moment from the map, switch to the view they need, adjust the clip boundaries, and save a protected copy to share.
6. **Repeat a drive.** A driver opens a saved route template or chooses **Use this route again** in History. BlackBox pre-fills the plan so the driver can verify the details, then arm or start as usual.
7. **Share a GPS-only trip.** A driver exports the GPX route for a map app, or shares a summary image with the route taken, trip metrics, highest speed attained and average speed.
8. **Plan a drive with stops.** A driver adds two stops and previews the full itinerary. When they are stationary near the first stop, BlackBox logs the visit and starts the stop timer. Video recording continues. The driver taps **Resume trip** when ready to leave. If they drive away without tapping, BlackBox records the departure after 500 m and resumes the itinerary after 1.5 km. Trip Summary shows the time spent at each visited stop.
9. **Schedule a departure.** A driver schedules two trips for the same day, including one from an address across town. If they reach the origin early, recording starts automatically. If they are away at the scheduled time, the trip shows **Missed start** and can still start on arrival. Trips whose scheduled time conflicts with an active recording show the conflict. BlackBox sends reminders and reports automatic starts and ends.

## 4. Functional requirements

### DUAL-01 — Simultaneous front and rear recording

- Offer a Dual Camera option for foreground video drives on supported device configurations. Check the front/rear camera pair and supported recording formats before presenting a drive as dual-camera capable. Keep the existing single-camera option available. For an armed drive that starts while BlackBox is locked or backgrounded, use the existing Trip Only start behavior.
- Record front and rear streams simultaneously over the same trip interval. Show both previews and the actual recording state. Align each saved view to the same trip timeline across Pause, Resume and chunk rollover. Keep audio aligned with the video where audio is enabled. Follow the existing location-on-video setting and freshness rules for each saved view.
- A complete dual-camera drive has **three distinct saved videos**. Each can be played and exported on its own.

| Saved video | Contents |
| --- | --- |
| **Rear only** | Full-frame rear-camera footage. |
| **Front only** | Full-frame front-camera footage. |
| **Combined** | Synchronized rear footage full-frame with front footage in an inset. |

- Record both camera originals during the drive and automatically render the combined video after Stop. Show the combined view as processing until it is playable. Retain the completed video. If rendering is interrupted, resume it when the app reopens or offer Retry when the driver needs to intervene. Recovery and retry must yield one combined output for the drive.
- If one feed becomes unavailable because of an interruption, system pressure or a capture error, continue recording the available feed and show which view is still recording. Preserve all usable footage and any gaps on the shared timeline. The Combined video identifies which camera was unavailable during affected intervals. The individual views expose their own gaps. If capture needs to stop, use the existing recoverable trip save behavior.
- Measure the storage cost of both originals, the combined result and temporary rendering files. If space becomes insufficient at Stop or during rendering, preserve usable originals, show the incomplete state, and offer a retry after space is freed.

### MEDIA-01 — Capture a moment during a Trip Only drive

- Provide a **Capture moment** action during an active, foreground Trip Only drive. Offer **Photo** and **Short video**. Camera use begins when the driver chooses to add media. GPS tracking continues through opening and closing the camera, recording, preview and save. Returning from the camera returns to the same active trip.
- Support capture, review, save and discard. Show elapsed clip time and a visible stop control. End short-video capture at 30 seconds if the driver has not stopped it. Audio is on by default for short videos. Show the audio control before recording so the driver can mute the clip. Request microphone permission when starting a clip with audio enabled. When audio is muted or the microphone is denied or unavailable, allow a silent clip and show its audio state. Photos request camera access only. Denied permissions leave the ongoing GPS trip usable.
- Link each saved attachment to the active trip and its capture timestamp. For clips, use the start timestamp and the location valid at that time. Associate a reliable timestamped GPS fix, or save the attachment with its timestamp and an unplaced state when a reliable fix was unavailable. In review, let the driver place an unplaced attachment on a recorded point and identify it as manually placed.
- Capture is available when the driver explicitly opens the camera from the trip screen. A locked or background GPS-only start continues tracking until the driver opens the app and chooses to capture. Show the state of an attachment if capture or save is interrupted by app backgrounding, a trip ending, storage exhaustion or a media error. If the trip ends during capture, close the GPS trip at its normal end time and retain recoverable footage as a draft. When the driver returns, offer **Save** or **Discard** for the draft linked to that trip. Retain already saved attachments and keep trip data available.
- New attachments are captured in BlackBox during the trip. The driver can review and place saved unplaced media after the trip. Photo library import and post-trip capture of new attachments are deferred.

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

- From a bookmark, offer an adjustable clip range around the moment. The default range is **30 seconds before and 15 seconds after**, limited to available footage. Use the existing trim controls and show any gap in the selected view. In a dual-camera drive, let the driver choose Rear only, Front only or Combined. The saved clip includes the selected view and continues to play after the source trip is cleaned up.
- Let the driver protect a saved clip from automatic cleanup and remove that protection later. Show protected items in the clip view and their use of storage. Let the driver explicitly delete a protected clip. When protected items take up most of the available space, surface the storage condition and available cleanup choices. Deleting the source trip preserves independently saved clips and follows the existing media provenance rules.
- Keep the existing source and any needed footage intact until a clip save succeeds or is discarded. After success, expose the saved clip through the standard share flow. A retry after failure must produce one saved clip per save attempt.

### STOPS-01 — Intermediate stops in trip planning

- Allow up to five intermediate stops between the start and final destination. The OSRM Route endpoint must support seven points including the start and destination. Use the existing place search, pin and current-location options to pick a stop. While preparing the plan, let the driver add, replace, remove and reorder stops. Display the start, numbered stops and final destination in travel order. Existing two-point plans open with an empty stop list.
- Use the selected order for the OSRM Route preview. Show the start, each stop and the destination on the map, with the planned distance and estimated driving time across all legs. After a change to any point or its order, update the preview so the route and totals correspond to the current itinerary. If the preview is unavailable, keep the confirmed itinerary usable with the existing offline arm and manual start behavior.
- Monitor the next pending stop in the itinerary for automatic arrival. Confirm that arrival only after a reliable location fix places the driver near the stop and the driver has remained stationary for the required period. Passing through the area while moving leaves the stop unvisited. The driver can also select an unvisited planned stop and tap **I’ve arrived** when a reliable fix places them **within 1 km of its planned location in any direction**. Manual arrival can confirm the stop before the automatic stationary check completes.
- On confirmed arrival, log the visit, save the arrival time and observed location, start the stop timer, and show **At stop** with a **Resume trip** action. Keep GPS tracking active and continue any video already recording. The timer records a visit as part of the existing drive. Trip Only capture of a photo or short video remains an explicit action under MEDIA-01.
- **Resume trip** advances the itinerary manually. If departure has yet to be recorded, use the tap time to end the stop timer. If BlackBox already recorded departure, retain that time and the resulting stop duration. When the driver leaves without tapping, use the first reliable fix **at least 500 m from the observed arrival location** to record the detected departure time and close the timer. Keep the itinerary waiting for Resume until a manual tap or a reliable fix **at least 1.5 km from the observed arrival location**, which automatically resumes it. Use straight-line distance from the observed arrival location for both thresholds. If the first usable fix after a GPS gap is beyond both thresholds, record the observed departure and resume once using the available evidence.
- Apply each arrival, departure and resume transition once per visit, including after repeated location updates or app recovery. Resume progresses the itinerary without starting a new trip or changing the selected recording mode. A visit can end through the driver's **Stop trip** action. When this happens before departure is recorded, close the timer at trip end and show that the trip ended at the stop.
- The start point can still trigger an armed trip, including a locked GPS-only start. A scheduled trip also follows SCHED-01. The final destination remains the automatic trip-end trigger when enabled. An intermediate visit does not end the trip. The driver can skip an intermediate stop and finish at the destination.
- Show the original planned stop order in Trip Summary and History. For each visited stop, display the arrival time, departure or trip-end time and duration. Distinguish confirmed visits from planned stops without a visit. Keep actual route and distance based on the recorded GPS trace. The GPX export continues to represent that trace.

### SCHED-01 — Scheduled trip starts

- Let the driver confirm multiple one-time scheduled trips for the same day. A confirmed origin can come from search, a map pin, **Use current location**, a reused trip or a template. Show each plan's origin, scheduled date and time, time zone, requested recording mode and status. Let the driver edit, reschedule or cancel it before it starts. Apply location and time changes to the plan, trigger and pending reminder together.
- **Early arrival.** Once a schedule is confirmed, verified arrival at its start area before the scheduled time automatically starts the trip when there is no active trip. A driver who is already at the origin when confirming the schedule can use **Start now**, wait until the scheduled time or leave and return to trigger an early start.
- **At the scheduled time.** Start automatically when BlackBox verifies that the driver is in the start area with a fresh eligible fix and there is no active trip. If there is an ongoing trip, show **Missed start** with the reason **Another trip was active**. Offer **Start now** when the active trip ends or **Reschedule**. If the driver is away or location cannot be verified, show **Missed start** with **Waiting for arrival**. If the app cannot execute at the scheduled time, reconcile the status from the available evidence when it can run and record the actual start time if a start follows.
- **Late arrival.** A plan waiting for arrival remains armed until it starts, is canceled or is rescheduled. Automatically start it once BlackBox verifies an eligible arrival and no trip is active. If the driver arrives while another trip is active, keep it waiting. Recheck when that trip ends and start if the driver is still in the saved start area with a fresh eligible fix. For a missed start caused by an active trip at the scheduled time, use the manual start or reschedule flow above.
- Use the same start flow for scheduled and manual starts and the Phase 2 start-area rules for verifying proximity and fix freshness. An ongoing trip, including a paused trip or a trip at an intermediate stop, prevents a second recording from starting. If multiple schedules qualify to start at once, prefer the earliest scheduled time, using confirmation order to break ties. Consume each schedule once, including when the driver uses **Start now**. Keep actual and scheduled start times separate. A foreground start uses the requested recording mode subject to its existing eligibility checks. An eligible locked or background start records in Trip Only mode under the Phase 2 rules. Automatic starts depend on iOS delivering eligible runtime and location updates.
- Send a local reminder 10 minutes before the scheduled time, or on confirmation when the trip is scheduled within those 10 minutes. Update or cancel pending reminders after edit, cancellation, a missed start or actual start. Send a separate notification after a trip actually starts automatically and after it ends automatically. A reminder identifies the scheduled time. Start and end notifications report the actual recording state without exposing the origin or destination on the Lock Screen. Notification permission governs delivery. Denial leaves trip recording available.
- Keep the schedule and its status across app reopen. Retain the confirmed stops and destination. The final destination triggers automatic trip completion when enabled. When a driver reuses a plan or template, the new plan has its own schedule.

### PLAN-01 — Saved trip templates

- Let the driver save a confirmed trip plan as a named template with start, ordered intermediate stops, destination, requested recording mode, and automatic start/stop preference. Provide a **Use this route again** action on a completed drive with a usable plan. The driver can choose a template or reuse a prior plan, then view and edit the pre-filled itinerary before using the existing arm or start flow.
- Saving or opening a template prepares a plan. The driver arms or starts it explicitly. Schedule times are per trip. To schedule a reused plan, the driver confirms its origin and chooses a new time. Editing a saved template affects future uses. Previously recorded trips keep their original plan details. Let the driver rename or delete a template independently of trip history.
- Reused plans follow the same preview, permission, start and arrival behavior as new plans. When online, refreshing the preview uses all selected points in order. A missing preview still allows offline arming or manual start with a confirmed itinerary.

### EXPORT-01 — GPS-only trip export

- Offer **Trip summary image** and **GPX route** in Trip Only Summary and History. The image contains the trip date, start and end times, duration, distance, recording mode, GPS coverage, duration of each visited stop, highest speed attained, average speed and a map of the route actually taken. Use readable labels and the driver's selected units. Use the same speed statistics as Trip Summary, derived from accepted recorded data. Label a statistic as unavailable when the recorded data cannot support it.
- Draw the recorded trace and preserve known gaps. If the map background is unavailable offline, draw the route on a plain background. If there are too few fixes to draw a route, show the coverage state in the image. Before sharing, indicate that the image reveals the recorded route and the places it passes through. Omit raw coordinates and attachment media from the image.
- The GPX file exports the available recorded trace in chronological order. Preserve fix timestamps and separate trace sections at pauses or known gaps. Before sharing GPX, indicate that it includes precise locations and timestamps. GPS-only attachments are shared individually through the media view.
- Use the existing share flow. Preserve the stored route, attachments and source history. Allow retry after cancellation or interruption without duplicating stored trip media.

### SUGGEST-01 — Suggested incident bookmarks

- Evaluate on-device hard-braking or impact signals as candidates for a bookmark during an active video drive. Show them as **suggested moments** in trip review with the time and available location. Drivers can keep or dismiss a suggestion. Confirmed suggestions use the same playback and clip workflow as manual bookmarks. When enough footage is unavailable, show the incomplete coverage.
- Measure usefulness and false positives on representative drives with potholes, speed bumps, hard stops, loose mounts and ordinary driving. Set thresholds and eligible conditions based on the results. Keep suggestions off for general release until the road-test evidence meets the release criteria. Limit early access to test or pilot configurations. Treat suggestions as a review aid and preserve manual bookmarks at all times.

## 5. Data, privacy and compatibility

| Area | Requirement |
| --- | --- |
| Trip identity | One trip owns the shared timeline, route and optional related media. A video identifies its role as rear, front or combined. A photo or short clip has its own capture time, placement state and type. Bookmarks retain their trip timestamp and distinguish manual, suggested and confirmed sources. A scheduled plan stores its chosen instant, time zone, origin, status and any missed-start reason separately from the actual recording start. |
| Stop visits | Store the planned stop identifier, observed arrival location, arrival time, departure or trip-end time, elapsed stop duration and itinerary resume state. Distinguish manual and detected transitions. Persist the open visit so the stop timer can be reconstructed after reopening. |
| Location | Apply the Phase 2 at-rest location protection rules to attachment and bookmark coordinates, planned and saved template endpoints and stops, observed stop visit locations, manually selected points and cached map data. Use the location-sharing notice for GPX files, route images and media that include location in pixels or metadata. |
| Permissions | Ask for camera and microphone access at the feature entry points that need them. Trip Only recording stays available when media access is denied. A camera permission change during a drive must leave existing GPS and saved media intact. Request notification permission when the driver schedules a trip and the app has yet to obtain a decision. |
| Sharing | A driver selects the intended camera view, attachment or trip export. Show when an output includes cabin footage, audio or location information. Store trip media locally and use the existing share flow for user-requested exports. |
| Compatibility | Existing single-camera and Trip Only sessions must remain readable. Continue using the original trip mode, location settings and video provenance for each record. Existing plans without stored stops or a schedule open with an empty stop list or no schedule, as applicable. The upgrade must preserve existing saved clips, media and GPS history. Sparse older traces keep their existing coverage labels. |
| Storage | Include all new saved media in storage totals. Protect clips explicitly selected by the driver from automatic cleanup. Preserve independently saved copies when the original drive is deleted. Remove transient processing and export files when no longer needed. |
| Recovery | Store enough state to distinguish saved, processing, failed or unavailable media. On reopen or retry, preserve existing playable outputs and reconcile unfinished work without duplicate videos, attachments, scheduled starts or recording notifications. |

## 6. Release acceptance

| Test | Pass condition |
| --- | --- |
| Three saved views | Record both cameras during a drive that spans a chunk rollover and a pause. Reopen one History entry with Rear only, Front only and Combined. Play and export each view independently. Confirm the same event appears at the same point in each view, with synchronized audio when enabled. |
| Device support and sustained capture | Verify eligibility, orientation, frame drops, audio sync, heat, battery and storage on representative supported iPhones. On an unsupported or interrupted configuration, the app presents the correct mode and preserves playable footage. When one feed drops, verify the other continues and Combined identifies the unavailable view for the affected interval. |
| Combined rendering failure | Interrupt or exhaust storage during rendering. Reopen the trip and play the available originals. Retry and verify one combined result with the correct duration, layout and location overlay. |
| Capture during Trip Only | Capture a photo and a short video in one drive, then cancel a third capture. Verify the requested media are attached, the trip retains the same start time and route, and GPS continues during the camera flow. Verify audio is on by default, capture stops at 30 seconds, and a muted clip flows through save and review. |
| Location and summary | Capture at two separate points and once during a GPS gap. Summary pins and thumbnails open the expected media. The GPS-gap attachment is visible by time and can be manually placed. On reopen, each item keeps the correct trip and location status. |
| Denial, background and interruption | Deny camera or microphone access, lock the phone, and test an armed GPS-only start. Confirm tracking continues where Phase 2 supports it, capture requires a foreground user action, and microphone denial still allows silent capture. End the trip during capture and verify the trip closes normally and a recoverable draft can be saved or discarded. |
| Bookmarks and sync | Mark a moment during capture and another during playback. Reopen the trip, seek from the map and from the moments list, and switch all available views. Verify the expected timestamp, movement of the recorded map marker, missing footage and GPS-gap states, and bookmark deletion without deleting media. |
| Clip protection | Verify the bookmark opens an editable range from 30 seconds before to 15 seconds after where footage exists. Trim an excerpt from a selected camera view. Protect the result, exercise automatic cleanup under storage pressure, and verify it stays playable. Remove protection and verify it becomes eligible under the existing cleanup policy. Delete the source trip and check the independently saved clip still plays with stable provenance. |
| Intermediate stop planning | Add, edit, remove and reorder up to five stops. Verify the app and OSRM support the seven-point itinerary and the map, planned distance and duration follow the latest order. Arm with the preview unavailable. Skip a stop and finish at the final destination. Confirm History shows the saved itinerary and actual route as distinct and that a two-point plan still works. |
| Stop arrival and dwell | Drive through the next stop area without stopping, then remain stationary nearby and verify one arrival and timer start. Confirm passing an out-of-order stop leaves it available for manual check-in. Check in manually within 1 km from different directions and verify the action is unavailable beyond 1 km. Reopen the trip and verify the visit timer and entry are preserved. Confirm GPS and any running video continue across the stop. |
| Stop departure and resume | Resume manually before 500 m and verify the tap sets departure. In another visit, leave without tapping and verify that at 500 m the stop duration closes while the itinerary still waits. At 1.5 km verify one automatic resume. Include a manual check-in away from the planned pin to prove both thresholds use the observed arrival location. Test manual Resume between the thresholds, a GPS gap covering both thresholds, and ending the trip from the stop. Verify Summary and History preserve the arrival, departure and duration. |
| Scheduled planning | Schedule several trips on the same day with current, searched, pinned and reused origins. Verify time-zone display, edit, cancel, reopening, and **Start now** consuming the schedule once. |
| Scheduled execution | Verify early arrival starts the trip, confirmation at the origin waits, and a driver verified at the origin starts when due. Verify an away-at-time plan shows **Missed start** and starts on eligible late arrival. Verify an active trip at the scheduled time produces **Missed start** and requires manual start or rescheduling. Test competing schedules, denied location permission, absent background runtime and eligible locked GPS-only starts on physical iPhones. Verify no duplicate or overlapping recordings. |
| Trip notifications | Verify the 10-minute reminder and one notification per actual automatic start or end. Test confirmation within 10 minutes, schedule edits, cancellation, early automatic start and denial of notification permission. Confirm that notifications reflect actual recording state. |
| Saved templates | Save a template with stops, reopen the app and confirm it pre-fills the original stop order. Rename and delete the template without changing recorded history. Reuse a previous drive’s itinerary. Test explicit arming, foreground and locked behavior, and using the template with the preview unavailable. |
| GPS-only export | Export a trip with a pause or GPS gap as GPX. Open it in a compatible viewer to verify coordinates, timestamps and separate sections. Open the summary image from the share sheet. Verify its trip metrics, stop durations, highest and average speeds, recorded route and visible coverage gaps. Test image generation offline and with insufficient GPS coverage. Cancel and retry both export types. |
| Suggested incidents | Compare suggestions against independently reviewed drive events and record missed events, false positives and coverage. Verify keep and dismiss actions. Enable the feature for release only after the agreed road-test threshold is met. |
| Storage and upgrade | Check all three videos, attachment files, protected clips and processing space in storage totals. Verify deletion, recovery after interruption, and reopening a Phase 2 drive after upgrading. |

## 7. Proposed delivery sequence

1. **Prove dual capture on-device.** Test supported camera pairs and recording presets. Measure real-device heat, power, timing and available storage. Decide which configurations qualify for release.
2. **Save and review all three outputs.** Implement synchronized originals, the combined result, recovery, the view selector and export. Verify that playback seeks across chunk boundaries for each view.
3. **Add Trip Only attachments.** Wire foreground capture and permissions into the existing tracking flow. Persist capture-time location and render the list and map pins in Summary and History. Exercise weak GPS, media denial and automatic trip stop.
4. **Add bookmarks, map playback and protected clips.** Build on the shared trip timeline and route. Verify view switching and clip protection at the storage limit.
5. **Add intermediate stops, scheduled starts, saved templates and GPS-only exports.** Update the planner and OSRM deployment to accept ordered waypoints. Add stop arrival, timing, departure and resume to the active trip flow. Add scheduled start rules and notification handling. Verify early and late arrivals, active-trip conflicts and locked starts on-device. Verify template reuse, offline arming, automatic completion at the final destination, GPX boundaries and the summary image.
6. **Evaluate incident suggestions and validate release.** Run the real-device and road tests, confirm storage budgets and decide whether to enable automatic suggestions based on the results.

## 8. Release validation and tuning

| Area | Evidence required before release |
| --- | --- |
| Capture formats and performance | Establish supported device and quality combinations, capture limits, sync tolerance and sustained recording targets for heat, battery and storage. Measure post-trip render time and temporary storage and verify recovery on reopening. |
| Automatic stop arrival | Tune the stop-area radius, accepted fix accuracy and stationary confirmation period on real drives. Include passing traffic, congestion and nearby stops. |
| Scheduled starts | Validate early, due and late arrivals with real location updates while the app is foregrounded, backgrounded and the phone is locked. Validate reminder delivery separately from recording starts. |
| Incident suggestions | Set signal thresholds, supported conditions and pass criteria for missed events and false suggestions after representative drive testing. |

## References

- [BlackBox Phase 2 PRD](https://github.com/BlackBox-Cam/blackbox-ios/blob/afffd7ef916b0d7c32726ec8f9466a0feb8b0b22/files/BlackBox_PRD_Phase2.md)
- [BlackBox implementation notes](https://github.com/BlackBox-Cam/blackbox-ios/blob/afffd7ef916b0d7c32726ec8f9466a0feb8b0b22/docs/implementation.md)
- [Apple AVFoundation multicamera capture sample](https://developer.apple.com/documentation/avfoundation/avmulticampip-capturing-from-multiple-cameras)
- [Apple background task scheduling](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate)
- [Apple local notification scheduling](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app)
