# EVENT-01 — Manual bookmarks

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [ActiveSessionView](../../BlackBox/Features/Recording/ActiveSessionView.swift), [ActiveSessionViewModel](../../BlackBox/Features/Recording/ActiveSessionViewModel.swift), [VideoPlayerViewModel](../../BlackBox/Features/Player/VideoPlayerViewModel.swift), [PlaybackTimeline](../../BlackBox/Models/PlaybackTimeline.swift), [RecordedRouteLoader](../../BlackBox/Services/RecordedRouteLoader.swift), [DatabaseManager](../../BlackBox/Services/DatabaseManager.swift).

## Build sequence

1. Add a trip-owned record with a stable ID, canonical trip timestamp and origin (manual during capture, manual in review or confirmed suggestion). Use one timestamp across camera views. An optional saved location comes from the accepted trace when supported. A missing location leaves the bookmark visible in the chronological list. Apply existing encryption rules to any stored coordinates.
2. Wire **Mark moment** to capture and in-trip playback. In capture take the timestamp through the trip clock. In playback resolve the active view’s offset through the shared timeline, rather than storing player seconds directly. Preserve bookmark time through Pause, Resume and chunk rollover. Serialize writes per event to keep retries idempotent.
3. Show bookmarks by timestamp in [trip review](REVIEW-01_Trip_Media_Review.md) and as distinct markers when placed. Picking one seeks in the current role and reports coverage or lists another playable role if its current selection has a gap. Reuse [map-synced playback](PLAY-01_Map_Synced_Playback.md) for seeking and [protected clips](CLIP-01_Protected_Clips.md) for excerpts.
4. A Trip Only attachment and a manual bookmark can share presentation ordering, with different actions and ownership. Remove bookmarks independently of recorded footage and exported clips. Keep manual marking available while [incident suggestions](SUGGEST-01_Incident_Suggestions.md) are off or unapproved.

## Verification

- Add bookmarks during capture and playback at the same canonical event and near a rollover. Compare the resulting seeks between all available roles.
- Exercise missing fixes, missing media, a paused gap, repeated persistence callbacks and reopening. Confirm deleting a bookmark leaves all footage and standalone clips available.
