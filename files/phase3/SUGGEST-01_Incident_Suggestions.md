# SUGGEST-01 — Suggested incident bookmarks

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [ActiveSessionViewModel](../../BlackBox/Features/Recording/ActiveSessionViewModel.swift), [TripController](../../BlackBox/Services/TripController.swift), [ActiveSessionView](../../BlackBox/Features/Recording/ActiveSessionView.swift), [EVENT-01 bookmarks](EVENT-01_Manual_Bookmarks.md). Add sensing and candidate evaluation behind the existing active-video lifecycle and keep the rollout disabled until approved.

## Build sequence

1. Prototype bounded on-device motion/speed sampling for hard braking and impact candidates during active video. Normalize to the trip clock and guard against missing or unreliable measurements, mount movement and invalid speed. Start and stop observers with the active recording lifecycle. Keep capture and GPS on their existing queues.
2. Translate a candidate into a review item with stable trip ID, time, signal type and available placement under the existing location encryption policy. Debounce closely spaced candidates and preserve footage coverage status. Keep or dismiss through the shared moments UI. A kept candidate becomes one editable bookmark and enters the existing clip flow; dismiss is durable.
3. Build a field evaluation set from independently reviewed examples and ordinary driving. Include potholes, speed bumps, hard stops, loose mounts and representative placements. Report count, rate and coverage of false positives, missed events and cases with insufficient data. Select operating thresholds from evidence and submit the documented go/no-go decision. Treat suggestions as prompts for review.
4. Keep the PRD’s release gate distinct from base Phase 3 acceptance. The manual bookmark path works while this capability is off. When enabled, make availability and suggestion origin visible and preserve all previous manual and confirmed bookmarks.

## Verification

- Replay bounded signal fixtures for each candidate class, noise, resume, interruption, repeated events and missing footage. Confirm idempotent keep/dismiss and playback at the right trip time.
- Run representative field drives and record device, phone mount, route and reviewed event outcomes without asking drivers to create hazards. Verify no sensor work when the video drive is inactive. Check that the disabled state leaves regular capture and manual bookmarks fully usable.
