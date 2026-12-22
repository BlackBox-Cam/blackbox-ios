# PLAY-01 — Map-synced playback

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [PlaybackTimeline](../../BlackBox/Models/PlaybackTimeline.swift), [VideoPlayerViewModel](../../BlackBox/Features/Player/VideoPlayerViewModel.swift), [RecordedRouteLoader](../../BlackBox/Services/RecordedRouteLoader.swift), [RecordedRouteViewModel](../../BlackBox/Features/RecordedRouteViewModel.swift), [RouteMapScreen](../../BlackBox/UI/Components/RouteMapScreen.swift). The current player maps offsets to recorded time, and the map has existing fix inspection.

## Build sequence

1. Establish a bidirectional mapping between canonical trip timestamps and offsets in each available video role. Use finalized chunk time ranges and their actual playable lengths. Treat Pause, missing chunks and per-view loss as intervals with no media. Provide explicit resolution outcomes for unavailable evidence. Preserve Phase 2 single-camera playback.
2. Expose a route selection event keyed to the original fix or a time supported by a recorded segment. Use the existing fix inspection path and restrict interpolation to contiguous, credible intervals. A planned stop or an approximate match provides no seek anchor by itself. At loops and overlapping roads select by stable fix identity as well as map position.
3. Advance the map marker from the selected player time translated to the trip clock. Cancel stale asynchronous seeks or position updates when switching views or closing the player. Keep regular player controls available during a route or map failure. Distinguish a missing fix/GPS gap from a missing video interval. Make sparse legacy traces clear in the UI.
4. Preserve canonical time when switching Rear only, Front only and Combined. When the chosen media has a gap, keep the requested timestamp and offer a playable role where available. Feed the same seek contract into [bookmarks](EVENT-01_Manual_Bookmarks.md) and the preview in [protected clips](CLIP-01_Protected_Clips.md).

## Verification

- Test round trips between recorded time and player time for legacy and multi-role chunks, with pauses, zero-length intervals, gaps and a failed role.
- Use a loop with colocated fixes, route scrubbing, a GPS outage, rapid role switches and taps while a seek is in flight. Confirm the marker and playhead stay aligned without jumping across unsupported intervals.
