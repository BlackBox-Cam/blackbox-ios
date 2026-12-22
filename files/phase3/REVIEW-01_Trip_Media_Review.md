# REVIEW-01 — Trip media review and management

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [SessionSummaryViewModel](../../BlackBox/Features/SessionSummary/SessionSummaryViewModel.swift), [SessionDetailViewModel](../../BlackBox/Features/History/SessionDetailViewModel.swift), [DriveReviewCards](../../BlackBox/UI/Components/DriveReviewCards.swift), [RouteMapScreen](../../BlackBox/UI/Components/RouteMapScreen.swift), [ShareService](../../BlackBox/Services/ShareService.swift), [StorageService](../../BlackBox/Services/StorageService.swift).

## Build sequence

1. Build one shared review model keyed by trip ID for Summary and History detail. Extend existing coordinators to pass an optional camera role or attachment ID when opening media. The History list retains one row per trip. Legacy single-camera trips use their existing playback path.
2. For dual drives, show Rear only, Front only and Combined with availability, processing and retry states. During partial coverage, keep the surviving view playable and identify the missing feed for the corresponding Combined interval. Selecting a different view preserves the same trip timestamp when available. Use [map playback](PLAY-01_Map_Synced_Playback.md) for timestamp resolution and explicit missing intervals. Use final artifact identity for share/export so the selected view determines the content.
3. Combine attachment thumbnails and appropriate moment controls in chronological order. Map pins point to stable attachment IDs. Co-located attachments remain individually selectable. Unplaced items remain visible with their time; placing one on a recorded fix updates location provenance. Loading or rendering media must leave route and GPS metrics accessible. Keep thumbnails lazy, and cancel row/view work on navigation and invalidation.
4. Reuse the existing share confirmation flow. Display relevant cabin view, audio or location content before share. Keep interrupted captures in a draft state with Save and Discard, tied to the completed trip until resolved. Deleting a single attachment removes its file, thumbnail and record. Trip deletion invalidates jobs and removes its owned recordings, attachments, visits, bookmarks, trace and previews. Independently saved clips follow [CLIP-01](CLIP-01_Protected_Clips.md).
5. Include live and final status in review without letting a stale async result recreate deleted content. Reconcile committed files and saved state after relaunch. Use the same display model for [stop visits](STOPS-01_Intermediate_Stops.md) so actual visit timing is distinct from planned pins.

## Verification

- Reopen one complete and one partial dual drive, a legacy video drive and a Trip Only drive with two colocated items plus an unplaced capture.
- Test camera selection, pending Combined retry, side-by-side view time, map selection, offline route review, share from each role and independent attachment deletion.
- Simulate deletion with active rendering or thumbnail work. Confirm the trip no longer reappears and retained standalone clips remain playable.
