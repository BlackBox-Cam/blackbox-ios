# Changelog

All notable changes to this project will be documented in this file.

## 2026-12-23 — Fix: crash when a place name reached the video overlay

- Recording crashed (`EXC_BAD_ACCESS` at address 0) on the camera data queue the first time a frame was drawn with a resolved place name. `VideoHUDSnapshot.location(at:)` compared dates with `Date <=`, which compiles to a back-deployment thunk that resolved to a null function pointer. It now compares with `timeIntervalSince`, with the same result.
- Module affected: `Models/VideoHUDSnapshot.swift`. No other `Date <=` / `>=` comparisons exist in the app.

## 2026-12-23 — Leaving and resuming at stops

- Distances from where you arrived, which you asked for instead of the PRD's (STOPS-01) 500 m and 1.5 km:
  - **Left the stop:** 200 m.
  - **Resumed by itself:** 500 m.
- **Speed:** both only count while driving, at 15 km/h or faster, so walking away from the car with the phone never counts. When a fix has no speed, BlackBox works it out from the distance and time since the previous fix.
- **Next stop:** once you've left a stop, parking at the next stop resumes the trip and checks you in there, even if it's under 500 m away. The usual parked check applies: about 8 seconds at walking speed or slower, within the stop's area.

## 2026-12-23 — Fix: I've arrived flashing

- **I've arrived** on the Trip Only stop card flashed on and off near a stop. The card refreshes once a second, and a GPS fix arriving just after a refresh looked slightly in the future, which failed the "fix at most 10 seconds old" check until the next refresh. A fix up to 2 seconds ahead now counts as fresh. The same applied to Near stop on the video screen.
- When you're within 1 km but there's no fresh fix, the note now says "Waiting for a steady GPS fix to check in." instead of asking you to get within 1 km.

## 2026-12-23 — Stops on the maps

- Trip stops, planned and added, are now drawn on the Trip Only live map, the route card on the summary and in History, and the full route map. Each is a numbered marker like those in the Stops list: filled once reached, outlined while still ahead, grey if skipped. Before, no map drew stops after planning.
- The summary picture's map draws them too, in the same style, and its framing widens so every stop fits.

## 2026-12-23 — Adding stops during a trip

- Both recording screens can add a stop during any trip, planned or not. Trip Only has a **Stop** button beside Capture moment; video has **Add stop** above Mark moment. Each opens **Add a stop** with two choices:
  - **Stop here** makes where you are now a stop and checks you in to it. It needs a GPS fix from the last 30 seconds, and isn't offered while you're already at a stop. The stop is named from Apple Maps, or "Stop at 14:32" if no name comes back within five seconds.
  - **Add a stop ahead** opens the place picker (search, pin or current location). The place becomes your next stop. BlackBox notes when you arrive as it does for planned stops, and offers I've arrived within 1 km and Skip stop.
- Added stops go just before the stop that was next, so planned stops keep their order. They have no limit; the five-stop limit applies to planning only.
- The Trip Only screen shows the stop card for a trip without a plan while it has a stop to show.
- **Stops** in the summary and History now include added stops, marked "Added". A trip without a plan shows them between Trip start and Trip end. The summary picture's stop count includes them.
- If the app closes while you're at an added stop on a planned trip, it reopens the trip paused, as it already did for planned stops. A trip without a plan is saved as interrupted, as before.

## 2026-12-23 — Scheduling several trips

- The planner's armed-trip screen has **Plan another trip**. It opens a new, empty plan and leaves the armed trip as it is. Only one trip can be armed at a time, so that plan ends with **Schedule this trip** in place of Arm trip and Start now.
- Home now lists every scheduled trip that hasn't started, earliest first; trips at the same time appear in the order they were scheduled. Before, it showed only the next one.
- Fix: Home hid **Plan a trip** once any trip was armed or scheduled, so there was no way to schedule another. The link now always shows. It reads **Plan another trip** when one is armed or scheduled, and always opens a fresh plan, so it never changes an existing one.

## 2026-12-23 — GPS update crash

- Avoided the Foundation date-comparison entry point that crashed when a GPS fix arrived. Compare numeric timestamps or intervals in the affected location, recording, scheduling, playback, and export checks. Older GPS batches still reach the trace stream without replacing the current fix.

## 2026-12-23 — Sharing a trip: design sheets, map in the picture, video drives

- The Share trip sheet now follows the design's three steps without leaving the sheet:
  - **Choose:** the GPX route and the trip summary.
  - **GPX:** "Share GPX route", with the warning about exact locations, the file row with its real size and parts (e.g. "38 KB · 2 parts · recorded route only"), Share GPX… and Back.
  - **Picture:** "Trip summary", with a preview of the picture itself, "Saved as a 1080 × 1350 picture" and Share picture….
- Each file is made when its step opens. Share… goes straight to iOS's share sheet, and shared files are named as in the design, e.g. "Trip 22 Dec 0742.gpx".
- The summary picture now shows your route on a dark Apple Maps map, credited "Map: Apple Maps" in the footer. Without a connection it falls back to the route on a plain background.
- **Video drives can be shared too.** Their Summary and Drive detail show Share trip with both the summary and GPX, and the picture's chip says "Video".
- The Trip summary option is now marked "Shows your route", because the picture includes the map and route.
- Fix: the picture preview stayed on its loader. The design's file names have spaces, and the preview looked the file up by a percent-encoded path. Shared files are now also cleaned up properly, and an existing file no longer gets overwritten.

## 2026-12-23 — Automatic start and stop, and scheduled start times

- **Scheduled trips start on the minute.** The time picker kept the seconds of when the sheet opened, so a trip set for 07:30 could be saved as 07:30:52. Times are now saved on the whole minute.
- **Arrival now stops an automatic trip.** It is checked on the trip's own GPS as it records. You need to have left the destination area, come back, and stayed there for 8 seconds at walking speed or slower. Before, it waited for an iOS region event, then used a location stream that pauses once the phone is still, which is exactly when you've parked.
- **An armed automatic trip starts when you drive off from its start,** once you've been at the start. Before, it was meant to start as you arrived, and that depended on the same region events.
  - While the app is open, BlackBox watches GPS continuously for this.
  - In the background, a region exit wakes a short GPS check. This needs location access set to Always, and records without video.
- Scheduled trips use the same continuous GPS while the app is open, so standing still at the start no longer delays the check.
- The planner, arm sheet and Home card now say the trip starts as you drive off.
- Tests: the schedule test now checks a due trip one second after its time. Checking at the exact time failed at random: the database keeps dates to the millisecond, so the saved time could read back a fraction later and the trip wasn't due yet.

## 2026-12-23 — Route maps: tapping fixed, drag to scrub

- Tapping the route on View route and Play from a place now lands anywhere on the line. Before, a tap only counted within 36 points of a recorded GPS point, so taps between far-apart points missed.
- On View route, Play from a place and Place a capture, a drag that starts on the route now scrubs along it:
  - View route moves the chosen GPS point.
  - Play from a place moves the chosen moment.
  - Place a capture slides the pin.
- A drag that starts off the route still moves the map. Taps on marked moments still open them.
- Fix: taps on the route still missed while taps beside it selected it, differently at each zoom. The touch position and the map's conversion were measured in different coordinate spaces, offset by the map's padding for the header and sheet. Both now use screen coordinates, and the gesture is on the map itself instead of a drawn touch area.
- Fix: Play from a place's back button and title sat in the middle of the top; they are on the left again. The hint reads "Tap or drag along the route".

## 2026-12-23 — Dual-camera startup

- Started the feed stall timeout when a writer accepts video, so camera warmup does not prematurely disable the other feed.
- Routed frames by their configured camera output and logged when a feed is disabled.

## 2026-12-23 — Dual-camera front orientation

- Applied the front camera’s horizon-level capture rotation and supported 16:9 framing in Both mode.
- Refreshed dual-camera preview orientation after its connection is attached.

## 2026-12-23 — Phase 3 design: the Trip saved page

- A Trip Only drive's summary now follows the Trip saved design:
  - The route map, which now shows a pin for each placed capture. The chosen capture's pin is larger.
  - The Captures card, which shares its selection with the map.
  - The Stops card.
  - Distance, Duration and Top speed tiles. Average and Location points sit underneath.
- The page ends with **Share trip**, then **Save route** (for planned trips) and **Delete trip** side by side. Save route opens the Save this route sheet and changes to "Route saved" once done. View route stays as the pill on the map.
- Drive detail for a trip uses the same card order, and keeps Share trip in the list.

## 2026-12-23 — Phase 3 design: Share a Trip Only drive

- "Export trip" is now a **Share trip** button. It opens a sheet with two choices:
  - **GPX route**, marked "Exact locations". It says how many parts the file has, e.g. "in 2 parts because of one GPS gap". With too few GPS points the option is greyed out and says "Too few GPS points".
  - **Trip summary**, marked "Route shape".
  - A note says photos and videos are shared one at a time.
- The confirmation for a trip export matches the design. GPX warns "This file shows exactly where you went" with the number of points and the times, then shows the file name and parts and notes that the plan isn't in the file. The picture warns that it shows your route's shape. Both offer Share… and Save to Files.
- The summary picture is now a 1080 × 1350 dark card. It shows the date and times (with the plan's start and end), a large distance, the route shape, Duration, Average, Top speed and Stops ("1 of 2 visited") tiles, and the GPS coverage.

## 2026-12-23 — Phase 3 design: Trip screen at a stop, and skipping stops

- A planned trip with stops has an itinerary card at the top of the trip screen, in place of the stop controls at the bottom:
  - **Driving:** a numbered badge, "Next stop · 1 of 2", the stop and its distance, then "Then Accra Mall, then East Legon · stops on arrival".
  - **Within 2 km of the stop:** I've arrived and Skip stop. I've arrived is greyed out with "You can check in when you're within 1 km of the stop." until you're close enough.
  - **At a stop:** the card gets an accent ring and shows "At stop 1 · stopped for 04:12", the arrival time, Resume trip and Skip next.
  - **After the last stop:** where the trip ends and how far is left.
- Stops can now be skipped. A skipped stop is saved with the trip, BlackBox then watches for the next stop, and the summary shows it as skipped.
- The summary's planned stops card matches the design. It lists the start, each stop with arrival, departure and a time-at-stop chip (or Skipped), and the end.

## 2026-12-23 — Phase 3 design: Route preview, schedule and saved routes

- The preview's panel is titled "Osu → 2 stops → East Legon", with the stops in order under it. The route card adds the number of legs. With stops, the automatic switch explains that stops are logged and only the end stops the trip.
- Schedule start is now a row, showing either Off or the scheduled time. Save as a route is a link. Arm trip and Start now sit side by side.
- The Schedule start sheet is redesigned: Today, Tomorrow, the day after, or Other… (a calendar), then a time wheel, the date and time zone, where it starts from, and what happens at that time. The confirm button reads "Schedule for 07:30".
- Save this route is a sheet with the name, what's saved with it (stops, recording mode, automatic start) and a note that scheduled times aren't saved.
- Saved routes is a full list. Each route shows its stops, a mode chip and a start chip, with Use. More opens Rename, Edit stops and Delete. The wording says "route" instead of "template" throughout.

## 2026-12-23 — Phase 3 design: Plan a trip with stops

- Plan a trip is now one itinerary card: START, numbered STOP rows and END, each with a remove button, and "Add stop · 2 of 5" at the bottom. Stops are drawn with plan-coloured numbered rings, the start as a green dot and the end as a dark square.
- Drag a stop onto another to reorder. VoiceOver offers Move earlier and Move later.
- Current location and Drop a pin sit under the card, with "Drag stops to change the order. Up to 5 stops between start and end." Saved routes is a row with your route names, and Scheduled trips appears once something is scheduled. Reverse the trip moved to the header.

## 2026-12-23 — Phase 3 design: Trip media review, viewer and placing a capture

- "Trip media" is now a Captures card: the route with a camera pin for each placed capture, a strip of 70pt thumbnails in the order they were taken (clip lengths, a no-location badge, Draft), and a line for the chosen capture with Open, Play, Place or Review. Tapping a pin chooses its capture.
- Opening a capture shows it full screen. You can swipe between captures under a "1 of 4" pill. Below are the time taken, where it is (from GPS, placed by you, or no location), a small map, and Share and Delete, with "Deleting a capture keeps the trip and its other captures." A draft offers Save to trip or Discard.
- Place shows the route full screen, highlights the stretch you drove within two minutes of the capture, and starts the pin at the nearest point in time. Tap the route to move it, then Place here or Leave without a place.

## 2026-12-23 — Phase 3 design: Capture a moment on a Trip Only drive

- The trip panel's bottom row is now a Capture moment bar with "2 captured". A draft waiting to be finished shows Review draft beside it.
- Capture moment opens a sheet with Photo and Short video cards, a "Record sound in videos" switch (remembered) and a note that GPS keeps recording. With camera access off, the sheet says "Camera access is off" and offers Open Settings.
- The camera is now full screen, with the trip clock and Sound on/Silent pills and an 84pt shutter. A clip shows "0:12 / 0:30" in red while it records. End trip stays at the bottom left.
- After a capture, the review shows the photo or clip above a panel with the time taken, whether it's on the trip's map, and Save to trip, Retake and Discard. If the trip ended while a clip was recording, it asks "Your trip ended during a clip" with Keep clip and Discard.

## 2026-12-23 — Phase 3 design: Clips you keep and Settings storage

- Clips has a Kept filter and a note under it, "3 kept clips · 1.1 GB. Automatic cleanup never deletes them." Cards show Kept with a lock, name camera-view clips by their view ("Rear only", "Today · 46 MB"), and keep Share, Keep and Delete on a long press.
- Settings' storage bar splits into drives, kept clips, other clips, Trip captures and videos being made, with each size in a key. When kept clips fill most of a nearly full limit, a warning says how much cleanup can still free and offers "Review kept clips", which opens Clips on Kept.
- Recording settings add "Mark moment while driving", which hides the button while recording. They also say whether both cameras work on this iPhone, and list Suggested moments as Testing.

## 2026-12-23 — Phase 3 design: Keep a clip and the saved clip

- Saving a clip of a moment opens "Keep a clip". It shows the moment's time, Rear only / Front only / Combined on a both-cameras drive, a strip with the moment marked and clock times under it, and Before / After / Length. A warning appears when the chosen camera skips part of the moment. "Keep this clip" is a switch, and Save clip shows the size.
- The saved clip opens with "Saved to Clips and kept", its length, view and size, a Kept switch, and the drive it came from (or "From a deleted drive"). Any clip can be kept or released from its player.
- Keep a clip and Trim now start on the view being watched, Combined included.

## 2026-12-23 — Phase 3 design: Player and Play from a place

- The drive player puts Rear only / Front only / Combined under the video. Moment flags sit above the playback bar (suggested ones in orange) and play from that moment when tapped. Hatched marks show where the chosen camera stopped. Mark sits beside the controls and reads "Marked" at a marked moment.
- When a view has no footage at the chosen moment, the video area says so ("No front camera footage here") and offers "Watch Rear only".
- "Where you were" shows the route with a dot that follows the video, plus the time, speed and distance so far. Tapping it opens Play from a place.
- Play from a place shows the whole route: tap anywhere to see the time, speed and how far into the drive it is, then Play from there. Tapping a dotted stretch explains there was no GPS and plays from its start. Drive detail opens it from "Tap the route to play from there".
- The player's tools are Trim, Keep a clip and Share (plus Merge for one camera), as 60pt buttons.

## 2026-12-23 — Phase 3 design: History and Drive detail

- History rows show what each drive holds: "3 views" or "2 of 3 views", moments, suggested moments, "Combined not finished", Trip only captures, and GPS notes or "Planned". Both-cameras drives show a cabin inset on the picture, and planned trips name their stops. A "Saved routes" button opens the planner's saved routes.
- Drive detail opens with the video: the picture, a play button and the length. Both-cameras drives also get Rear only / Front only / Combined, and Play opens the player on the chosen view.
- Marked and suggested moments share one "Moments" card on Drive detail and Drive saved. Marked moments have Play and Save a clip; suggested ones have Keep and Dismiss. A long press deletes a mark.
- "Use this route again" is a row with the route under it. Share, Merge and Delete drive sit side by side.

## 2026-12-23 — Phase 3 design: recording and Drive saved

- On a both-cameras drive the front feed is a 160 × 90 inset under the top pills. Tapping it swaps the two previews. A stopped feed shows a "Front stopped" tile and a dismissible "Front camera stopped" card, and the speed panel reads "Rear camera only".
- Mark moment is a HUD button above zoom on every video drive. A saved mark shows "Moment marked · 08:36:51" at the top for four seconds.
- A planned stop shows as a card beside the inset: "At stop 1 · still recording" with its timer and Resume trip, or I've arrived near an unvisited stop.
- Drive saved for a both-cameras drive lists Rear only, Front only and Combined with length, size and Play. Combined shows that it is being made or offers Try again, with a note under the card. Play opens the player on that view.

## 2026-12-23 — Phase 3 design: Home

- Home's start card has a Rear, Front and Both camera row under Video. Both is disabled on iPhones that can't record both cameras. Rear and Front set the same "Start with camera" setting as Settings.
- Home shows the next scheduled trip as Scheduled, Checking your location or Missed start, with Start now, Edit or Reschedule, and Cancel. It replaces the last-drive card while it is shown.
- The last-drive card shows a "3 views" chip for both-camera drives. Added the shared `InfoChip`.

## 2026-12-23 — Phase 3 recovery and schedule coverage

- Persisted manual and detected stop transitions and restored open stop visits after interruption.
- Added retry for video finalization, removed abandoned share exports at launch, and shared schedule regions for matching origins.
- Preserved the original trip ID and stop timer on reopen. Resuming video or GPS recording creates a trace gap for the interruption. Trip completion closes open visits in the same database transaction.
- Required fresh arrival evidence after a location gap and freed region slots when schedules miss their start because another trip was active. Added regression coverage for recovery, late arrivals, overlapping trips, and temporary file cleanup.

## 2026-12-22 — Phase 3 release verification

- Made antimeridian exports conform to GPX 1.1 and verified a synthetic export with the official schema and GDAL.
- Extended the synthetic Phase 2 upgrade fixture to cover the schedule, template, visit, and incident tables.
- Verified the Release and Thread Sanitizer simulator suites and built the unsigned iPhone Release configuration.

## 2026-12-22 — Phase 3 incident suggestion pilot

- Added opt-in Debug motion sampling and candidate filtering during active video.
- Added suggested moment review, clip coverage status, and durable keep or dismiss through the existing bookmark workflow.
- Kept suggestions off in Release builds. The pilot flags possible hard braking and impacts, and kept bookmarks retain their suggestion origin and use the shared trim window.

## 2026-12-22 — Phase 3 GPS-only trip exports

- Added PNG summaries and GPX export to Trip Only Summary and History, with format-specific location disclosures.
- Preserved recorded section boundaries and fix timestamps in GPX, and rendered the summary route offline with trip metrics and stop durations.
- Generate temporary files after the sharing confirmation. Export legacy GPS checkpoints as isolated points, show unavailable metrics explicitly, and report Save to Files failures.

## 2026-12-22 — Phase 3 scheduled trip starts

- Added one-time schedules, revision-checked edits and cancellation, explicit Start now, and missed-start reasons.
- Added location and time evaluation, shared recording claims, and local reminders and recording notices.
- Persisted the chosen time zone and actual recording start separately. Added verified early and late starts, a GPS-only background fallback, and recovery of interrupted schedule claims.
- Reconcile reminders against schedule revisions and queue automatic start and end notices from durable recording transitions.

## 2026-12-22 — Phase 3 trip templates and History reuse

- Added encrypted named templates with independent editing, renaming, and deletion.
- Added editable route reuse from History with the existing preview and explicit arm or start flow.
- Keep saved templates independent of recorded trips and the armed plan. Show a notice when a reused Dual Camera setting is unavailable.

## 2026-12-22 — Phase 3 stop visits and dwell

- Added automatic and manual check-in, dwell, departure detection, and manual and automatic itinerary resume to both recording modes.
- Stored encrypted stop visits and added arrival, departure and dwell to Summary and History.

## 2026-12-22 — Phase 3 ordered waypoint planning

- Added stable intermediate stops to Planning, including editing, reordering, and removal.
- Extended OSRM route previews to seven ordered waypoints and added regression coverage for request ordering and encrypted plan persistence.
- Invalidate stale route requests when endpoints or stop order change, reverse the stops when swapping endpoints, and keep the itinerary usable when routing fails.

## 2026-12-22 — Phase 3 M4 bookmarks and protected clips

- Added timestamped manual bookmarks and route-synced seeks with explicit GPS and camera gaps.
- Added role-specific bookmark excerpts, protected clip controls and storage accounting.
- Open an editable excerpt from 30 seconds before to 15 seconds after a bookmark, preserve source provenance, and hold source footage during export. Completed protected copies remain playable after source-trip deletion.
- Added synthetic coverage for timeline boundaries, loop anchors, clip recovery and cleanup protection.

## 2026-12-22 — Phase 3 M3 Trip Only attachments

- Added in-trip photo and short-video capture with microphone controls and recoverable drafts.
- Added media review, map pins, manual placement, sharing and deletion in Summary and History.
- Added synthetic attachment coverage for capture-time placement, draft recovery and record ownership.
- Default short-video audio on, enforce a 30-second recording limit, and keep GPS tracking active during capture. Preserve a playable draft if the trip ends or capture is interrupted.

## 2026-12-22 — Phase 3 M2 dual-camera recording and review

- Added foreground dual-camera recording, live front preview and per-camera chunk coverage.
- Added the Combined render and retry flow, with missing-feed labels and selected-view playback, trim and sharing.
- Gate dual recording on a supported front and rear camera pair and format. Use a shared audio source and let the surviving view continue when the other feed stalls, including during thermal throttling.
- Preserve the requested trip time during camera-view changes and disclose cabin footage, audio, and location when sharing.

## 2026-12-22 — Phase 3 M1 shared trip persistence

- Added camera-role chunk metadata, bidirectional playback timing and stable encrypted itinerary stops.
- Added recoverable video output staging and centralized trip deletion across History, Summary, Settings and storage cleanup.
- Extended the Phase 2 fixture tests with migration rollback, camera gaps, output recovery and deletion invalidation.
- Preserved two-point plan decoding and playback of pre-Phase 3 single-camera chunks. Made publication retries idempotent and kept independent clips when deleting a source trip.

## 2026-12-22 — Phase 3 M0 baseline

- Added a synthetic Phase 2 store fixture test for single-camera chunks, clip provenance, encrypted plans and trace boundaries.
- Added database regression cases for duplicate and conflicting trace writes and retrying a rejected plan claim after reopen.
- Recorded the app and test-target build, seven-point public OSRM smoke check, and outstanding Ghana deployment verification.
- Fixed main-actor isolation in the upgrade fixture so the tests can access Swift 6-isolated models and assertions.

## 2026-12-22 — Phase 3 requirements and guides

- Indexed the Phase 3 product requirements, milestones, and eleven feature guides in the repository instructions. Aligned the plan and guides with the final PRD, including waypoint, scheduling, export, and release acceptance rules.

## 2026-12-22 — Speed chart to the updated design

- The interactive Speed over time chart now follows the updated design. It shows every saved GPS point as a dot on the line, with speed gridlines, the dashed average, and the top speed marked. Estimated points are drawn hollow.
- Tap or drag the chart, or use the slider and ‹ ›, to choose a point. Below the chart it shows the point's time, speed, "Point N of M", coordinates with Copy, GPS accuracy and altitude ("Not saved" when none was recorded). An estimated point instead says which good fix it repeats.
- Pinch, or use − and +, to zoom to 2×, 4× or 8×. Drag the bar under the times to pan, and Reset goes back to 1×.
- The slider under the chart matches the design: a plain track with a ringed thumb, grey until a point is chosen.

## 2026-12-21 — App icons and signing

- Updated the default, dark, and clear-light app icon assets.
- Set the development team for automatic signing and changed the Release bundle identifier to `com.bouncy.BlackBox`. Normalized Xcode project formatting.

## 2026-12-21 — Interactive speed chart

- Added zoom, point selection, and scrubbing to the shared speed chart. Selected points display their saved GPS coordinates and available accuracy and altitude.

## 2026-12-21 — Drag to inspect recorded GPS points

- Drag the selected GPS marker in Map or Route only to read the time, speed, and coordinates of nearby recorded points.
- Defer map projection until after annotation layout to avoid blocking the map during a drag.

## 2026-12-20 — Device-aware recording storage

- Hide storage presets above available device space minus 5 GB and lower oversized caps automatically.
- Keep the reserve even with No limit selected. Show an explanation and prevent new recordings when the device is at or below the reserve.

## 2026-12-20 — Map thumbnails for trip-only drives

- Show an Apple Maps snapshot beneath recorded routes in trip-only thumbnails, with a route diagram when the basemap is unavailable.

## 2026-12-20 — Center the endpoint picker on current location

- Open the map around the current location for a new pin. Keep an existing endpoint centered when editing.

## 2026-12-20 — Name planned trip endpoints

- Resolve current-location choices and dropped pins to place names. Use coordinates as the label when place lookup is unavailable.

## 2026-12-20 — Preserve armed trips while editing

- Keep the saved plan armed until the driver explicitly saves changes or cancels it. Returning from the editor restores the saved plan.

## 2026-12-20 — Full-screen route map

- "View route" opens the route full screen, as in the design. It shows a back button, the drive's time with its mode and number of GPS points, and a key for Recorded, No GPS and Planned. Map / Route only and recenter sit above a bottom sheet.
- The bottom sheet shows the distance driven with its coverage badge, a GPS point you can step through ("GPS point 132 of 214", time, speed and coordinates), and "Show planned route" for planned trips.
- GPS gaps are drawn as dotted links. The chosen point is marked on the map with its time and speed.

## 2026-12-20 — Summary and drive detail cards

- Summary and History's drive detail now show the same cards: route, distance driven, Duration / Average / Top speed, then Location points and File size as tiles (Phase 1's recording details; trips show Location points only), notices, and the speed chart last.
- Drive detail follows the design's header: a round back button, "Today, 07:42", and "Trip only · planned trip · 07:42 – 08:08".
- Trips in History end with View route and Delete trip. Video drives keep Play video, Share, Merge and Delete drive.

## 2026-12-20 — Trip recording screen fixes

- The trip screen's bottom panel keeps its designed height, so the live map fills the screen above it. Before, the panel grew to cover half the screen.
- Before GPS reports a speed, the panel shows a muted "--" instead of a dash in the large speed font.
- The "Trip only · no camera or microphone" note uses the route icon, as in the design.

## 2026-12-20 — Drive summary

- Merged the Phase 1 and Phase 2 drive summary into one page. A chip shows the recording type ("Video drive", "Trip only", or "· planned trip"), and Done sits beside it. The header reads "Drive saved" or "Trip saved".
- The speed chart now sits at the top, followed by the route, distance driven, Duration / Average / Top speed, notices, and Recording details.
- The route card has a "View route" pill. When GPS was too weak to draw a map, it says so and confirms the video and times are saved.
- Distance driven notes partial or missing GPS, and shows the planned distance. Notices explain frames without an overlay, and show when a trip started automatically or stopped on arrival.
- Trips end with View route and Delete trip. Video drives keep Play video, Share and Delete.

## 2026-12-20 — History and overlay preview maintenance

- Removed unused History filter code after the segmented filter redesign.
- Made the overlay preview’s road shape nonisolated for SwiftUI shape conformance.

## 2026-12-20 — First run, permission screens and launch errors

- First run follows the five-step design: welcome, camera and microphone (NEEDED / OPTIONAL), location (NEEDED / FOR PLANS), location on video with a live preview, and ready, with tips and Camera / Microphone / Location status.
- Added "Allow location access", shown before iOS asks when a trip starts.
- "Your location will be on the video" replaces the alert before the first video recording. It offers "Record trip only instead".
- Launch errors name the cause: "Unlock your iPhone to continue", or "Your saved locations can’t be opened" when the route key is missing.

## 2026-12-20 — Home, History and Share details

- Home: the last-drive card shows a route thumbnail and one line of figures. The armed-plan card reads "Trip armed" or "Trip planned", with the design's copy and button weights. The running-trip card shows Speed, Driven and distance Left. The Storage card stays separate.
- History: the header counts trips, the filter is the segmented All / Video / Trip only control, and rows are tagged "Video" or "Trip only". Rows also note "Too few GPS points", "Partial GPS" or "Planned". Trip rows show their route, and planned trips show "Start → End".
- Share: the location notice now reads "This video shows where you were" or "No location on this video".

## 2026-12-20 — Planning flow

- Rebuilt the planner as two steps from the Phase 2 design. "Plan a trip" has inline start and end search, Swap, Current location, Drop a pin, and results with their area and distance from the other end. The route preview shows the map, the suggested distance and driving time, Record as, and "Start and stop automatically".
- Arm trip with automatic start on shows "How this trip starts and stops" first. With it off the button reads "Save plan". Start now arms the plan and starts recording. Arming or saving returns to Home.
- Restyled the endpoint picker sheet with a search-unavailable notice, a labelled pin, and the chosen place's coordinates.
- Route previews keep the routing service's driving time. Plans saved earlier still open.
- The Video / Trip only control now marks the selected option with a raised surface and ink text, on Home and in the planner.
- Planned routes on the live trip map use the plan colour.

## 2026-12-20 — Trip-only recording screen and access dialogs

- Rebuilt the trip-only recording screen to the Phase 2 design: a full-screen live map with the planned route, start, destination and current position; TRIP and GPS pills; a "To …" card with the distance left; a "Started automatically" banner; and a bottom panel with speed, top speed, distance and Stop.
- Removed Pause from trip-only drives. Video drives keep Pause.
- Added "Saving trip…" and "Trip ended, not saved yet" states in the panel, with "Try saving again".
- Added "Camera access is off" and "Location access is off" dialogs before a start. Camera off offers "Record trip only instead".
- Shared the Stop control and route markers as design-system components.

## 2026-12-19 — Appearance selector layout

- Kept Appearance options on one line and added a stacked layout or menu when the Settings row is too narrow.

## 2026-12-19 — Camera switch stabilization

- Kept the live preview layer attached through camera changes and deferred preview rotation updates until the switch settled.

## 2026-12-19 — Front-camera recording geometry

- Applied AVFoundation’s horizon-level rotation to the active preview lens and requested landscape framing on cameras that support dynamic aspect ratios.
- Applied the front lens’s horizon-level capture angle before composing footage and telemetry into the landscape writer canvas.

## 2026-12-19 — Burned-in video overlay layout

- Moved capture telemetry into two bottom-corner plates. Time and speed sit on the left. Place and coordinates sit on the right when enabled.
- Matched the design’s unavailable-place and GPS-loss states, including last-fix age after signal loss.

## 2026-12-19 — Phase 2 onboarding and drive review

- Added first-run setup and the location-on-video preference in Settings. New recordings honor the preference while preserving time, speed, and route tracking.
- Added route-first Summary and Drive Detail layouts with GPS coverage, planned distance, and automatic trip events.

## 2026-12-19 — Phase 2 screen design

- Updated Home, planning, GPS-only recording, History, Settings, and sharing using the exported Phase 2 layouts and existing BlackBox components.
- Added an in-memory live route preview for GPS-only recording.

## 2026-12-18 — Phase 2 M6 regression suite

- Added a shared Swift Testing target for trace payload compatibility, checkpoint authentication, measured distance, arrival dwell, and capture-time HUD selection.

## 2026-12-18 — Phase 2 M6 compact trace storage

- New encrypted trace batches use a smaller lossless payload. Previously saved traces still open.

## 2026-12-18 — Phase 2 M6 matching evaluation

- Added offline comparison of GPS and OSRM Match using independent distance and road references.

## 2026-12-18 — Phase 2 M5 video location overlay

- Burned fresh latitude, longitude, and a nearby place label into recorded video, alongside speed and timestamp.
- Added sharing disclosure and a saved-drive notice when some frames lack the overlay.

## 2026-12-18 — Planned routing and automatic trips

- Added optional OSRM previews, separately displayed planned distance, and opt-in automatic start and arrival stop.
- Added a route-only diagram for offline review, app-owned video recording lifetime, and clearer encrypted-storage launch errors.

## 2026-12-18 — Phase 2 M4 drive planner

- Added endpoint search, map pins, and current location in the Home planner.
- Armed plans can be edited, canceled, or started manually in the selected recording mode.

## 2026-12-18 — Phase 2 M4 planned-trip storage

- Added encrypted planned endpoints, durable arming, and atomic claims through the shared trip controller.

## 2026-12-17 — Phase 2 M3 GPS-only drives

- Added GPS-only recording with Pause, Resume, Stop, and save retry.
- Summary and History keep GPS-only metrics and maps while hiding media actions for drives without playable video.

## 2026-12-17 — Phase 2 M2 recorded route maps

- Session Summary and History detail show route sections, start and end markers, and an inspector for original GPS fixes.
- Older drives display a lower-detail route from available GPS checkpoints.

## 2026-12-17 — Phase 2 M2 recorded distance

- Live, saved, and recovered drive distance use the accepted GPS trace, preserving turns and excluding route gaps.
- Distance shows partial or unavailable coverage where appropriate and keeps historical metrics for older drives.

## 2026-12-17 — Phase 2 M2 GPS trace capture

- Video drives persist filtered GPS traces in encrypted batches with pause and GPS-gap boundaries.
- Crash recovery uses the latest saved trace fix and labels interrupted traces incomplete.

## 2026-12-17 — Phase 2 M1 deferred media setup

- Camera and microphone setup begins in the video recording flow. Launch leaves the capture session and codec probe idle.
- Unavailable camera access shows a recording error. Video still records with audio off when the microphone is disabled or unavailable.

## 2026-12-17 — Phase 2 M1 trip timing and recovery

- Trips store recording mode, start and stop reasons, and active duration. Drive duration displays use the saved active duration when available.
- Crash recovery uses the latest saved recording evidence for the trip mode and records an interrupted stop.

## 2026-12-17 — Phase 2 M1 trip ownership

- The app-owned trip controller guards duplicate video starts and Stop claims and writes session transitions and speed checkpoints in order.
- A failed startup releases the trip claim and cleans up the empty session.

## 2026-12-17 — Phase 2 M1 checkpoint migration

- Database startup migrates Phase 1 checkpoints to encrypted storage and retries unfinished cleanup before opening the drive library.
- Checkpoint reads, writes, and session deletion use the encrypted table through the existing database API.

## 2026-12-17 — Phase 2 M1 encryption foundation

- Added a versioned checkpoint cipher that authenticates the checkpoint and trip identity, plus a Keychain store for the encryption key.

## 2026-12-17 — Recording Pause

- Manual and critical-storage Pause close the active video and audio chunk. Resume opens a new chunk, so playback omits the paused interval.
- Paused location checkpoints are skipped, and the saved distance excludes jumps across a pause.

## 2026-12-17 — Phase 2 M0 baseline

- Added a synthetic Phase 1 SQLite upgrade fixture and nine GPS replay scenarios for persistence and telemetry work.
- Recorded the Phase 1 build, Pause investigation, and OSRM Route smoke checks on three Ghanaian corridors.

## 2026-12-17 — Landscape recording screen

### Changed

- The recording screen is now landscape only, as in the updated design: footage on the left with the HUD over it, and Mute, Stop and Pause in a rail on the right. The rest of the app still turns with the phone.
- Segment status and distance moved onto the footage, bottom right. The zoom selector and Muted pill stay.
- The overheating and storage-full dialogs are wider, with their two buttons side by side.
- The back button only shows before recording starts; Stop is the way out of a drive.

### Added

- The "Phone is warm" and "Storage almost full" banners can be dismissed; they come back if the warning ends and returns.

## 2026-12-17 — Launch and loading

### Added

- Launch screen with the BlackBox mark on the app background, in light and dark.
- Loading screen: the full logo draws in over the launch mark, then lists the start-up steps (Opening your drives, Checking storage, Getting the camera ready) if starting takes longer.
- "BlackBox couldn’t start" screen with Try again, replacing the plain error message.

### Changed

- The loading screen stays up for about 2 seconds on a normal launch so the logo can finish drawing (skipped with Reduce Motion, and when retrying).

## 2026-12-17 — Merge flow

### Added

- Five-step merge flow from the design: Choose (drives and clips, in order), Review (joined preview, colour timeline, reorder, remove, trim), Trim a part, Merging (progress ring, time left, per-part ticks, Cancel) and the new clip opening with a "Made from N parts" summary.
- Merging now joins drives and clips together, each optionally trimmed, in one export.

- A merged clip keeps its "Made from N parts" summary and coloured timeline every time it opens (new `editedClip.mergeParts` column, added to existing databases on launch).
- Clip players have Trim, Share and Delete, as in the design; Trim can now cut a saved clip into a new clip.

### Fixed

- A clip trimmed from a merged clip is now tagged "Trimmed" instead of "Merged".

### Removed

- The old merge sheet (Whole drive / Part of drive) and the Clips grid's merge-selection mode.

## Unreleased (2026-04-04)

### Added

- Created the initial feature/module folder structure under `BlackBox/BlackBox/` (`App/`, `Models/`, `Protocols/`, `Services/`, `Features/` with subfolders, `UI/`).
- Added GRDB models: `Session`, `LocationPoint`, `VideoChunk`, `EditedClip`, plus `Loadable<Value>`.
- Added database layer: `DatabaseManagerProtocol` and `DatabaseManager` (async GRDB I/O via `Task.detached`).
- Added `DependencyContainer` (`@MainActor`, not `@Observable`) to hold shared services.
- Added service protocols: `CameraServiceProtocol`, `LocationServiceProtocol`, `SpeedServiceProtocol`, `StorageServiceProtocol`, `ThermalMonitorProtocol`.
- Scaffolded navigation: `RecordingCoordinator` + `HistoryCoordinator`, destination enums, `MainTabView`, and placeholder screens.
- Added Info.plist permission strings (camera, microphone, location, photo library) and background modes (audio, location).
- Updated `BlackBoxApp` to use `.task`-based startup with error handling and launch-time container initialization.
- Added `docs/implementation.md` as a codebase index for ongoing work.
- Added shared SwiftUI `cardStyle()` modifier (`UI/CardStyle.swift`).
- Added `CaptureEngine` (AVFoundation capture session engine on a dedicated serial queue with a documented concurrency invariant).
- Added `CameraService` (`@MainActor @Observable`) as a UI-safe wrapper for `CaptureEngine`.
- Added `ThermalMonitor` (`@MainActor @Observable`) as the first M6 service, observing `ProcessInfo.thermalStateDidChangeNotification` via `NotificationCenter.notifications(named:)` and exposing `thermalState` / `shouldThrottle` / `shouldWarn`.
- Added the first app-wide M6 thermal banner on Home by wiring shared `ThermalMonitor` warning episodes into `HomeViewModel` / `HomeView`, including per-episode dismissal for thermal elevation, critical overheating, and system-pressure warnings.
- Added matching app-wide M6 thermal/system-pressure banners to both History screens (`SessionHistoryView` and `SessionDetailView`) using the shared `ThermalMonitor` warning episode state and per-episode dismissal behavior.
- Added the final app-shell M6 thermal/system-pressure banner to Settings via a lightweight `SettingsViewModel`, keeping the shared warning source and per-episode dismissal behavior consistent with Home and History.
- Extracted duplicated thermal warning banner UI, warning-presenting view-model glue, and shared distance/session-duration formatting into `UI/ThermalWarningBanner.swift`, `Protocols/ThermalWarningPresenting.swift`, and `UI/DisplayFormatting.swift`.
- Hardened active-session idle-timer control by making `ActiveSessionViewModel` own screen-awake state through a recording-owner token, preventing stale/deinitialized recording VMs from turning auto-lock back on during an active session.
- Added `CameraPreviewRepresentable` (`UIViewRepresentable`) to host `AVCaptureVideoPreviewLayer` for the live camera preview.
- Added Active Session UI scaffold: `ActiveSessionView` + `ActiveSessionViewModel` and extracted HUD/control views (`RecordingTopHUD`, `SpeedDisplay`, `RecordingBottomControls`).
- Added `RecordingEngine` (`@unchecked Sendable`) using `AVAssetWriter` (HEVC primary, H.264 fallback) with `Mutex` flags for `isRecording` and `isMuted`.
- Added startup HEVC detection with automatic fallback to H.264 (`VideoCodecDetector` + `DependencyContainer.activeVideoCodec`).
- Added `CaptureEngine` capture delegates to route video/audio sample buffers to the active `RecordingEngine` (guarded by `Mutex`).
- Added DEBUG-only 60s auto-stop test recording output (saved under the app’s storage layout in `Documents/BlackBox/`).
- Added microphone `AVCaptureDeviceInput` to `CaptureEngine` so recorded clips can include audio when not muted.
- Updated `CaptureEngine.currentVideoDimensions` to report dimensions consistent with capture connection rotation so the writer can be configured with matching width/height.
- Fix audio mute sync by writing silent audio buffers while muted (preserves timestamps/duration so playback stays aligned).
- Added `RecordingQualityPreset` and wired bitrate behavior (avg < cap) with midpoint caps for High/Standard/Compact; Compact defaults to 720p/24 for PRD-size-oriented recording.
- Updated `RecordingEngine` to enforce video bitrate caps (`kVTCompressionPropertyKey_DataRateLimits`), set expected source frame rate / keyframe interval, add DEBUG-only bitrate growth logging, and reduce AAC audio bitrate to 64 kbps.
- Fixed Swift 6 concurrency warnings by marking `RecordingQualityPreset` computed properties as `nonisolated` (safe pure values used from capture queues).
- Fixed a front camera recording orientation issue by refreshing the capture video connection after camera toggles and re-applying the current rotation angle.
- Avoid recording transient stretched/mis-rotated frames during camera toggles by briefly gating sample-buffer appends while the session reconfigures.
- Added five-minute segmentation by rotating the active `RecordingEngine` into new chunk files; DEBUG builds rotate faster for easier validation.
- Added DEBUG-only segment boundary validation logs that compare chunk durations (AVAsset) against the expected rotation interval and the total chunk duration against the on-screen elapsed time.
- Added HUD overlay rendering in the video capture delegate: timestamp + speed placeholder composited onto frames via `HUDOverlayRenderer`.
- Preserve CMSampleBuffer attachments when creating HUD-processed video sample buffers (improves compatibility with writer expectations).
- Improve HUD overlay debugging by logging one-time success/failure reasons when HUD frame processing is (or isn’t) active.
- Fix HUD overlay sample-buffer creation by generating an output video format description for the processed pixel buffer before calling `CMSampleBufferCreateReadyWithImageBuffer`.
- Update `ActiveSessionView` HUD UI to mirror the burned-in overlay format (timestamp + speed in a compact top-left box).
- Added `AudioSessionService` to configure `AVAudioSession` (`.playAndRecord`, `.mixWithOthers`) and route interruption notifications to `ActiveSessionViewModel` so calls temporarily mute audio and restore afterwards.
- Added `StorageService` + updated `StorageServiceProtocol` to define the on-disk layout (`sessions/{id}/chunks/`, `clips/`, `thumbnails/`) and provide storage usage + remaining-time estimation + cap enforcement helpers.
- Persist `VideoChunk` metadata to the database each time a chunk file finalizes (rotation + session stop).
- Upgrade `ActiveSessionViewModel` into a fuller state machine (`.idle`, `.recording`, `.paused`, `.completed(Session)`) and persist `Session` lifecycle state to the database.
- Add crash recovery on launch: any sessions left `active`/`paused` are marked `completed` using the last finalized `VideoChunk`.
- Wire `ActiveSessionView` to `ActiveSessionViewModel` for the end-to-end flow (start recording → chunk files on disk → stop → session saved → navigate to session summary).
- Prevent auto-lock during active recording by toggling `UIApplication.shared.isIdleTimerDisabled`.
- Optimise HUD overlay timestamp formatting by caching the formatted timestamp once per second (reduces per-frame overhead) with a DEBUG perf warning if a frame exceeds 16ms.
- Added `LocationService` for M3 as an `@MainActor @Observable` wrapper around `CLLocationManager` with `nonisolated` delegate callbacks bridged to `@MainActor`.
- Wired continuous location updates into the recording lifecycle so sessions request permission automatically, start publishing `currentLocation` on entry, and stop location updates when the session ends.
- Added task-based two-minute location checkpoint logging in `ActiveSessionViewModel`, persisting `LocationPoint` rows at session start, every 120 seconds, and when the session stops.
- Handle GPS signal loss during checkpoint logging by caching the last valid `CLLocation` and persisting that position with `isEstimated = true` when Core Location reports `horizontalAccuracy < 0`.
- Added `SpeedService` for M3 as an `@MainActor @Observable` wrapper that converts `CLLocation.speed` into a formatted display value, defaults to km/h, optionally supports mph, and tracks top speed in memory.
- Wired `SpeedService` into the active recording flow so valid location readings update live speed/top speed during recording, and `topSpeedKmh` is persisted to the `Session` record at each checkpoint and when the session ends.
- Calculate `Session.averageSpeedKmh` on session end by querying persisted `LocationPoint` rows, excluding stationary samples below `2 km/h`, and saving the arithmetic mean with the final session record.
- Calculate `Session.totalDistanceMetres` on session end by iterating persisted `LocationPoint` rows chronologically, skipping estimated points, and summing `CLLocation.distance(from:)` between consecutive valid coordinates.
- Replace the burned-in HUD speed placeholder with live speed text by pushing `SpeedService.currentSpeedFormatted` through `ActiveSessionViewModel` into `CaptureEngine`, which now reads the value safely from a `Mutex<String>` on the capture queue.
- Replace the placeholder session summary screen with a real 2×3 metrics grid backed by `SessionSummaryViewModel`, showing duration, distance, average speed, top speed, GPS point count, and file size along with Play / Share / Delete actions.
- Upgrade `SessionSummaryViewModel` into the real M3 summary coordinator for data loading and cleanup: it now loads chunk counts, provides formatted summary strings, and deletes session files plus cascade-backed database records before dismissing the summary flow.
- Reconcile M3 docs with the current branch by correcting the default recording preset, fixing the `LocationService` source path, and explicitly marking in-app playback as deferred to M4.
- Fix `CameraPreviewRepresentable` so the live `AVCaptureVideoPreviewLayer` updates its rotation angle with interface orientation instead of remaining portrait in landscape.
- Fix music-playback interruptions during recording by preventing `AVCaptureSession` from auto-configuring the shared audio session, leaving `AudioSessionService` in control of the `.mixWithOthers` recording policy.
- Narrow recording auto-mute behavior so generic audio-session interruptions no longer mute the microphone path; BlackBox now keeps recording external-app audio scenarios live and only forces mute for explicit built-in microphone mute interruptions.
- Fix Bluetooth-connected recording input loss by preferring the built-in microphone across audio route changes and allowing Bluetooth A2DP playback without switching the capture path away from the phone mic.
- Re-apply the no-auto-lock policy on app foreground/active transitions from `ActiveSessionViewModel` so long recordings are less likely to lose the screen-awake state unexpectedly.
- Fix long-session summary/media drift by auto-stopping and finalising the current recording when the app resigns active or `AVCaptureSession` is interrupted, and route those interruption-driven completions through the normal Session Summary flow.
- Fix interruption/call mute alignment by back-filling silent audio across timestamp gaps before resumed audio samples are appended, so the audio track stays aligned with video after the interruption ends.
- Added `files/BlackBox_M4_Metadata_Contract.md` as the authoritative M4 trim/merge provenance contract for `EditedClip`, and linked it from the M4 guide, AGENTS reference mapping, and living docs so future M4 work uses consistent timestamp and provenance semantics.
- Expanded the M4 metadata contract with clarified product decisions: `EditedClip.filePath` remains absolute, merge supports both saved clips and raw session media, raw-session merge entry points live in `SessionDetailView` and `VideoPlayerView`, trimmed session ranges can be merged, and mixed-format inputs re-encode at the highest quality available.
- Added `BlackBox/Features/Player/VideoPlayerRepresentable.swift` for M4 as the `UIViewControllerRepresentable` bridge around `AVPlayerViewController`, accepting an `AVPlayer`, showing native playback controls, disabling Picture in Picture, and guarding against redundant player reassignment on updates.
- Added `BlackBox/Services/VideoCompositionBuilder.swift` for M4 as the off-main-actor `AVMutableComposition` builder that concatenates video chunk URLs into a single playback/editing timeline and errors clearly when no chunks are available or composition tracks cannot be created.
- Refined `VideoCompositionBuilder` to eliminate strict-concurrency warnings by keeping async AVFoundation asset loading inside a detached task that resumes a checked continuation, avoiding deprecated synchronous APIs and non-Sendable `Task.value` crossings.
- Added `BlackBox/Features/Player/VideoPlayerViewModel.swift` for M4 as the `@MainActor @Observable` playback loader that fetches session chunks, builds a stitched composition, creates an `AVPlayer`, and publishes `Loadable<AVPlayer>` state with task cancellation on teardown.
- Replaced the placeholder `BlackBox/Features/Player/VideoPlayerView.swift` with the real M4 player screen, including a session date/duration header, close/trim/share toolbar actions, full-screen playback presentation, and coordinator wiring through `DependencyContainer.makeVideoPlayerViewModel(sessionId:)` from the Home and History flows.
- Added `BlackBox/Features/Player/TrimView.swift` for M4 as the trim-sheet UI, with draggable start/end markers on a timeline bar, live duration and estimated-size feedback, and confirm/cancel actions ready for TrimViewModel/export wiring.
- Added `BlackBox/Features/Player/TrimViewModel.swift`, `BlackBox/Services/VideoEditorService.swift`, and `DependencyContainer.makeTrimViewModel(sessionId:)` for the first M4 trim-export path, loading session chunk compositions, exporting trimmed clips via `.passthrough` remux into `BlackBox/clips/`, and persisting `EditedClip` records with absolute-path storage and source provenance metadata.
- Extended the M4 trim export path with `.presetHighestQuality` fallback when passthrough export fails at non-keyframe boundaries, and now drive the trim-sheet progress bar from `AVAssetExportSession.states(updateInterval:)` during export.
- Added `BlackBox/Features/Clips/SavedClipsViewModel.swift` and replaced the placeholder `SavedClipsView` with the first M4 Clips screen, including async clip loading, merge-selection mode, row checkmarks, toolbar Merge/Cancel actions, a bottom `Merge (N)` button, and Clips-tab wiring through `DependencyContainer.makeSavedClipsViewModel()`.
- Added the first M4 merge execution path for saved clips: `SavedClipsViewModel` now validates same-format selections, exports merged clips through `VideoEditorService` using `AVMutableComposition` + `.passthrough`, persists merged `EditedClip` metadata with flattened provenance, and shows merge progress/error state in `SavedClipsView`.
- Extended the saved-clip merge path so mismatched codec/resolution selections no longer fail early; they now export through `.presetHighestQuality` while retaining the existing merge progress overlay and merged `EditedClip` persistence flow.
- Upgraded the M4 Saved Clips list presentation with async thumbnail generation, visible duration and file-size metadata, and trimmed/merged type badges for each clip row.
- Persist Saved Clips thumbnails into `BlackBox/thumbnails/` through `StorageService`, reusing cached JPEG thumbnails on reload and keeping thumbnail generation off the main actor with `AVAssetImageGenerator`.
- Wired M4 Saved Clips playback: clip row taps now navigate through `ClipsCoordinator` / `ClipsDestination` into `VideoPlayerView`, and `VideoPlayerViewModel` can now load either a stitched session composition or a single persisted `EditedClip` by ID.
- Added confirmed swipe-to-delete for M4 Saved Clips, removing the clip file, cached thumbnail, and `EditedClip` record together while updating the list state in place.
- Replaced the remaining trim placeholders in the Home and History playback flows with the real `TrimView` sheet, adding History trim sheet routing so session playback can open the actual trim UI from both entry points.
- Added raw-session merge entry routing for M4 by exposing Merge actions from `VideoPlayerView` and `SessionDetailView`, and presenting a dedicated merge-entry sheet from the Home and History coordinators while the source-agnostic merge execution task remains separate.
- Added the first source-agnostic merge domain for M4: `MergeCandidate` now represents both saved edited clips and raw-session selections, and `SessionMergeEntryViewModel` can build whole-session or trimmed-range raw merge candidates from session chunk metadata.
- Enabled raw-session and mixed-source merge execution from the session merge entry sheet, including whole-session raw merges, trimmed-range raw merges, and raw-plus-saved-clip combinations with visible merge progress and merged `EditedClip` persistence.
- Corrected merged clip metadata persistence so codec and resolution now describe the actual exported file by inspecting the merged asset after export, instead of storing placeholder values for re-encoded outputs.
- Fixed Saved Clips auto-refresh so newly saved trimmed or merged clips now appear without manually leaving and re-entering the Clips tab, using a shared clips-library invalidation signal between trim/merge flows and the Clips screen.
- Adjusted interruption handling in `ActiveSessionViewModel` so app/capture interruptions now pause the active recording session instead of finalising it, cancel recording-side timer/logging tasks while paused, persist the session as `paused`, and resume the session state/tasks when interruption-ended notifications arrive.
- Revised the interruption handling change so app/capture interruption notifications no longer pause or finalise the session; the recording state is left untouched and only the independent audio interruption path continues to react when the OS reports microphone-specific interruption events.
- Clarified the pre-implementation M5 scope in `docs/implementation.md`: M5 will use one reusable share-confirmation surface, upgrade `SessionDetailView`, keep Home tab navigation simple, broaden storage-cap options with a 20 GB default and no-cap support, and expose explicit Settings cleanup-policy choices with `Delete largest edited clips first` as the default policy.
- Added the first M5 sharing infrastructure: `ShareService` now owns share/export intents, `SharePresenterView` bridges those intents into `UIActivityViewController` and `UIDocumentPickerViewController`, and `DependencyContainer` / `MainTabView` now mount the shared presenter once for app-wide reuse.
- Added the reusable M5 share-confirmation sheet with file name, duration, file size, and a `> 50 MB` warning banner, and replaced the old Recording flow share placeholder with the real confirmation surface.
- Wired M5 sharing through the current user entry points: Session Summary, session/clip playback, and Saved Clips now all route share actions through `ShareConfirmationItem` into the shared confirmation UI and `ShareService`, with segmented raw sessions being merged into a temporary MP4 for share/export when needed.
- Replaced the placeholder Home screen with the first real M5 dashboard implementation, including a `HomeViewModel` backed by `Loadable<Session?>`, a start-recording hero button, a last-session summary card, and a storage-usage card with cap-aware progress and near-full warning copy.
- Replaced the placeholder History screen with the first real M5 session list implementation, including `SessionHistoryViewModel`, a `Loadable<[Session]>`-driven scrollable list, swipe deletion, edit-mode multi-select bulk deletion, and coordinator-driven tap navigation into session detail.
- Replaced the placeholder Settings screen with the first real M5 preferences form, wiring `@AppStorage` for recording quality, speed unit, default camera, audio capture, storage cap, auto-cleanup, cleanup policy, and appearance, and aligned Home’s storage-cap default handling with the new `No Cap` sentinel behavior.
- Added M5 auto-cleanup integration by making `StorageService` enforce the configured storage cap after each finalized recording chunk, deleting persisted sessions or edited clips through coordinated file-system and database cleanup while protecting the active recording session from removal.
- Added the M5 theming layer by introducing `UI/Theme.swift`, moving the app shell to a reactive appearance preference instead of a hardcoded dark scheme, and replacing the Settings theme picker with an immediate-apply Light Mode toggle while keeping dark mode as the default.
- Added the M5 touch-target audit layer by introducing a shared `UI/TouchTarget.swift` helper, enforcing `48×48 pt` minimum button targets across the app’s explicit action surfaces and preserving `56×56 pt` minimums for the recording controls used while driving.
- Audited the M5 coordinator flows and confirmed the required Home, History, Clips, and immediate Settings-appearance paths are already wired correctly in the current tab-shell coordinators, so no additional code reconciliation was required for the accepted flow set.
- Added the M5 storage-warning thresholds by centralizing shared `< 500 MB` warning and `< 100 MB` critical states, showing the new low-storage banner on Home, and auto-pausing active recording with an in-session critical banner once remaining storage falls below the critical threshold.
- Wired persisted settings into a reactive app-wide settings surface so non-theme preferences no longer require relaunch: Home now refreshes when storage settings change, next recordings pick up updated camera/resolution/audio preferences, active/session speed formatting follows the current speed unit, and the shared speed/camera services are reconfigured when Settings values change.
- Centralized stale media-path recovery in a new `MediaPathResolver`, so persisted chunk and clip file paths are reconciled against the current BlackBox storage layout and legacy `Documents/Recordings/` fallback in one place.
- Updated playback, raw-session merge, trimming, clip merging, thumbnail generation, clip deletion, and session share/export to use the shared media-path resolver instead of duplicating path-recovery logic or depending on stale persisted absolute paths.
- Fixed the share/export presenter regression by changing `ShareService` to present `UIActivityViewController` and `UIDocumentPickerViewController` from the active topmost UIKit controller after SwiftUI sheet dismissal, replacing the hidden-host presentation path that was failing to show the popover while resolving original media file URLs with `resolvingSymlinksInPath()` and `standardizedFileURL` immediately before presentation.
- Replaced the tab-shell `try? await container.shareService.share(...)` calls with `do/catch` handling so Home, History, and Clips now show a `Share Failed` alert with the underlying error message when a share request cannot be completed.
- Applied `URLFileProtection.completeUntilFirstUserAuthentication` to saved media that can later be shared or exported, covering finalized recording chunks plus trimmed, merged, and share-generated video outputs.
- Closed the last M5 History gap by replacing the placeholder `SessionDetailView` with a real VM-backed detail screen that shows session metrics and supports the required Play, Share, and Merge actions through the History coordinator flow.
- Fixed temporary-file cleanup for share/export by deleting merged-session files created under `URL.temporaryDirectory/BlackBoxShares` after share completion, Files export completion or cancellation, and immediate failures, while also removing failed partial exports from `VideoEditorService`.
- Added session deletion to the History detail flow, wiring `SessionDetailView` through `SessionDetailViewModel` and `StorageService`/`DatabaseManager` so users can remove a session directly from the detail screen and immediately refresh the History list afterward.
- Moved the History bulk-delete action out of the bottom toolbar and into a bottom safe-area inset so the destructive button stays fully tappable above the tab bar during multi-select mode.
- Added Home navigation for the last session card and introduced a shared session-library refresh controller so Home updates after completed recordings and session deletions across Home and History flows without requiring a relaunch or manual refresh.
- Fixed front-camera preview rotation by making `CameraPreviewRepresentable` use camera-position-aware landscape angle mapping, so rotating the phone no longer turns the front preview in the opposite direction.
- Fixed front-camera recorded playback rotation by making `ActiveSessionViewModel` apply the matching camera-position-aware landscape rotation mapping when configuring the capture connection, so front-camera videos no longer play back rotated opposite to device movement.
- Limited recording sessions to landscape capture angles by making `ActiveSessionViewModel` use only `landscapeLeft` / `landscapeRight` rotation values and default portrait starts to `landscapeLeft`, keeping recorded chunks in a landscape geometry even when recording begins with the phone upright.
- Fixed front→back recording rotation after in-session camera switches by reapplying the target camera’s landscape capture angle immediately after `toggleCamera()`, so later footage no longer ends up upside down when the session started on the front camera.
- Synced the architecture, implementation, and PRD docs with the current codebase by documenting the reactive settings surface, session-library refresh controller, stale media-path resolver, topmost-controller share/export presentation, expanded storage and cleanup rules, session detail flow, and the final landscape-only recording behavior.
- Added device-backed zoom controls to the recording flow by exposing the active camera’s supported zoom factors through `CaptureEngine` and `CameraService`, preferring virtual multi-camera devices where available, and rendering a recording-screen zoom selector from those factors instead of hard-coded zoom presets.
- Adjusted the zoom selector to start at the device’s actual minimum supported zoom factor and format zoom labels without rounding that minimum upward.
- Fixed the zoom selector on ultra-wide-capable devices by preserving AVFoundation’s `displayVideoZoomFactorMultiplier` instead of clamping it to `1`, so the UI now shows the correct `0.5×` floor when the active camera supports it.
- Added M6 thermal throttling to the recording pipeline by wiring `ThermalMonitor` into `ActiveSessionViewModel`, adding queue-owned format throttling/restoration in `CaptureEngine`, and rotating chunks on thermal transitions so new writers match the updated capture dimensions and effective preset.
- Added the first M6 critical thermal alert to the recording screen, using a modern SwiftUI alert that recommends ending the session or repositioning the phone and only reappears after the device cools and a later critical episode occurs.
- Added the shared M6 thermal warning episode model and extended `ThermalMonitor` to own app-wide warning state, per-episode dismissal, and future system-pressure episode hooks so the remaining Home/History/Settings banner work can reuse one source of truth.
- Escalated system-pressure capture interruptions from log-only recording events into shared thermal warning episodes, with explicit clearing when interruptions end or the recording flow tears down.

### Changed

- Moved app entry point to `BlackBox/BlackBox/App/BlackBoxApp.swift`.
- Moved the initial SwiftUI root view to `BlackBox/BlackBox/UI/ContentView.swift`.
- Updated `BlackBox.xcodeproj/project.pbxproj` to:
  - Target iOS 18.0 (`IPHONEOS_DEPLOYMENT_TARGET = 18.0`).
  - Enable strict concurrency (`SWIFT_STRICT_CONCURRENCY = complete`).
  - Lock orientation to portrait only (generated Info.plist orientation keys).
- Updated `CameraService` to configure `CaptureEngine` at init (no external sample-buffer delegate wiring).

### Notes

- Local builds require selecting a Development Team in Xcode (`Signing & Capabilities`) to satisfy code signing.
- M2 recording defaults documented: foreground recording + prevent auto-lock; presets for High/Standard/Compact with bitrate caps; 5-minute chunks with a dev override; HUD burned into recorded video; speed placeholder `0` until M3.
- Default camera preference is persisted in `UserDefaults` (`blackbox.defaultCameraPosition`).
- `DependencyContainer` now instantiates and owns `ThermalMonitor`, preparing the recording and app-shell flows for upcoming M6 thermal-warning wiring.

### Changed

- Reconciled the requirements and design docs with the implemented recording preset system: the app-wide default preset is `Compact (720p / 24 fps)`, with `Standard (720p / 30 fps)` and `High (1080p / 30 fps)` remaining available in Settings.
- Reconciled thermal documentation so recovery restores the pre-throttle user-selected preset instead of assuming a fixed `1080p / 30 fps` path, and iOS Critical thermal behavior is documented as warning-plus-reduced-quality rather than forced finalisation.
- Clarified the pre-implementation M6 policy: thermal throttling always falls back to `Compact`, recovery prefers exact prior format/frame-duration restoration, Home/History/Settings also show dismissible thermal/system-pressure banners, and system-pressure interruptions are treated as escalated user-visible warnings.
