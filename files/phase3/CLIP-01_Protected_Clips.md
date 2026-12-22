# CLIP-01 — Save and protect a bookmarked clip

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [TrimViewModel](../../BlackBox/Features/Player/TrimViewModel.swift), [VideoEditorService](../../BlackBox/Services/VideoEditorService.swift), [EditedClip](../../BlackBox/Models/EditedClip.swift), [StorageService](../../BlackBox/Services/StorageService.swift), [SavedClipsViewModel](../../BlackBox/Features/Clips/SavedClipsViewModel.swift), [DatabaseManager](../../BlackBox/Services/DatabaseManager.swift).

## Build sequence

1. Open the existing trimmer from a bookmark with a trip timestamp and a selected media role. Compute a draft range over playable media. The default is 30 seconds before and 15 seconds after the bookmark. Show gaps and clamp at boundaries. Reuse [map playback](PLAY-01_Map_Synced_Playback.md) so the selected excerpt keeps the same event across role changes.
2. Resolve original chunks by trip, camera role and time interval. Preserve the existing clip provenance and add role/source information where needed. Pin needed source bytes for the save attempt so cleanup cannot remove them mid-export. Release pins on successful save, cancellation or failure. Resolve explicit source deletion and ongoing export through storage ownership rather than allowing a partial clip to become visible.
3. Write the export to a temporary path and commit a playable independent copy with a stable attempt ID. Recover or discard incomplete outputs on relaunch. Share only finalized media. Keep independently saved clips playable after original-drive cleanup or manual source deletion. Reconcile references without requiring source chunks for playback.
4. Add a persisted protection flag with a compatible default for existing clips. Offer protect, unprotect and explicit delete in the clip flow and show protected bytes in storage. Exclude protected clips from every automatic cleanup path that can remove them. If protected files consume the available space, surface eligible cleanup choices and use the existing storage failure path rather than silently deleting protected content.

## Verification

- Verify the default range and its bounds near the start and end of the trip, across rollover and gaps, and after choosing each available camera role. Verify source provenance, expected frames and export outside BlackBox.
- Retry after export interruption. Drive automatic cleanup and the free-up-space action at a storage limit with protected and unprotected clips. Explicit deletion of a protected clip remains available.
- Delete the original drive after save and verify independent clip playback. Test cleanup during pending export, reopen after a partial output and a store containing legacy clips.
