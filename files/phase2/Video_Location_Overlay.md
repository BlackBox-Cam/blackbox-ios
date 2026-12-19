# VID-01 — Burned-in location

[Phase 2 guide index](../BlackBox_Phase2_Feature_Implementation_Guide.md) · [PRD](../BlackBox_PRD_Phase2.md) · [Implementation plan](../BlackBox_Phase2_Implementation_Plan.md)

**Existing entry points** — `CaptureEngine.setHUDSpeedText`, `HUDOverlayRenderer.render`, `RecordingEngine`, playback and editing/export flows. The renderer already caches overlay images and draws the existing speed/timestamp into capture frames.

1. Extend the capture interface from a single speed string to a small immutable HUD snapshot. A snapshot carries time, speed, accepted coordinates and their capture-time validity, plus a place label keyed to a compatible fix or bounded lookup area. Cross the concurrency boundary through the capture engine’s existing synchronized configuration pattern. Reset the value between trips and retain session-specific context across chunk rotation.
2. Perform reverse geocoding outside the AVFoundation capture path through a protocol. Choose platform implementations compatible with iOS 18+, and test actual Ghana label quality. Coalesce requests by elapsed time and movement. Ignore late responses that belong to a previous trip, an outdated fix or an incompatible area. Keep a small bounded cache. If persisted, store cache coordinates and labels encrypted. Use fresh coordinates while a name is pending or unavailable. Suppress or mark stale coordinates after the agreed freshness interval. [Apple MapKit reverse geocoding](https://developer.apple.com/documentation/mapkit/mkreversegeocodingrequest) · [Core Location geocoding](https://developer.apple.com/documentation/corelocation/clgeocoder)
3. Resolve the overlay using the capture time associated with each frame and the latest eligible fix at or before it. Keep video presentation timestamps and wall-clock location timestamps in a common time reference before comparing them. Update overlay imagery when displayed values or output dimensions change. Draw timestamp, speed, name, latitude and longitude within the landscape safe composition at supported presets. Use separate bottom-corner plates, with time and speed on the left and place and cardinal coordinates on the right. Dim unavailable rows and use last-fix age in place of stale coordinates. Omit the right plate when the location overlay is off. Cap each plate independently and preserve readability at supported frame sizes.
4. Leave capture and export media timing intact. Persist the original overlay in the video samples, so chunk concatenation, trimming and merging retain each source frame’s text. Confirm user-facing copy explains that coordinates travel with exported video. Verify both normal capture and the renderer’s failure path so a rendering issue does not look like a successful location overlay.

**Verify** — Frame extraction before and after movement, around a rotation and around a delayed geocode response. Confirm name/coordinate agreement, GPS stale and unavailable states, place lookup offline, cold start and old footage. Exercise front/rear camera, both landscape orientations, chunk rotation, thermal quality changes, mute and pause, and trim/merge/share output outside the app. Compare frame drop rate and audio sync to the video baseline.

## Related guides

- [REC-01 — Shared trip lifecycle and recording without media](Recording_Without_Media.md)
- [Dense GPS trace, encrypted storage and compatibility](GPS_Trace_and_Encryption.md)
- [Implementation checks across features](Verification.md)
