# BlackBox — M4 Metadata Contract

This document is the authoritative metadata contract for Milestone 4 playback, trimming, merging, and saved-clip work.

Use it together with:

- `files/BlackBox_M4_Playback_Editing.md`
- `files/BlackBox_Implementation_Plan.md`
- `files/BlackBox_PRD_Phase1.md`

If an M4 implementation detail conflicts with an earlier example snippet, this contract wins for `EditedClip` metadata semantics.

---

## Purpose

M4 introduces non-destructive edited media:

- trimmed clips
- merged clips

Those edited outputs must preserve provenance back to the original recorded sessions and chunks while still exposing the actual playable duration of the exported file.

---

## Core Rules

### 1. `EditedClip.startTime` and `EditedClip.endTime` are absolute source-media timestamps

These fields represent the source timeline positions covered by the edited output.

- For a trimmed clip, they map to the selected range in the original session timeline.
- For a merged clip, they map to the earliest and latest source timeline points represented by the merged output.

They are provenance metadata, not a replacement for playback duration.

### 2. `EditedClip.durationSeconds` is the authoritative playback duration

`durationSeconds` must always reflect the actual playable duration of the edited file on disk.

- For trims, this is the selected range length.
- For merges, this is the sum of the merged clip durations.

Do not derive playback duration from `endTime - startTime`.

### 3. `sourceSessionIds` stores all unique contributing session IDs

This field must contain every original session that contributed media to the edited output.

### 4. `sourceChunkIds` stores all derivable contributing chunk IDs

Populate `sourceChunkIds` whenever the contributing chunk set can be determined.

Do not leave this empty by default if the source chunks are known.

### 5. Merge provenance must be flattened and deduplicated

When merging edited clips:

- flatten their provenance
- deduplicate session IDs
- deduplicate chunk IDs

Do not store only intermediate edited-clip references as provenance.

### 6. `filePath` stays absolute

`EditedClip.filePath` must continue using an absolute filesystem path, matching the current branch storage behavior.

M4 must not introduce path normalization, relative-path reconstruction, or mixed-format path persistence for edited clips.

---

## Field Semantics

### `startTime`

The earliest source-media timestamp included in the edited output.

### `endTime`

The latest source-media timestamp included in the edited output.

### `durationSeconds`

The actual runtime of the exported clip.

### `clipType`

One of:

- `trimmed`
- `merged`

### `sourceSessionIds`

JSON array of all unique source session IDs represented by the edited output.

### `sourceChunkIds`

JSON array of all known source chunk IDs represented by the edited output.

---

## Expected Behavior by Operation

### Trimmed Clip

- `clipType`: `trimmed`
- `sourceSessionIds`: one source session ID
- `sourceChunkIds`: all chunk IDs touched by the selected range
- `startTime`: absolute trim start in source timeline
- `endTime`: absolute trim end in source timeline
- `durationSeconds`: actual selected duration

### Full-Length Trim

- Same metadata rules as a normal trim
- `sourceChunkIds`: all chunks in the source session
- Still produces a new non-destructive edited clip record

### Cross-Boundary Trim

- Same trim rules apply
- `sourceChunkIds` must include every crossed chunk
- Export path may use passthrough or re-encode fallback, but metadata semantics do not change

### Same-Format Merge

- `clipType`: `merged`
- `sourceSessionIds`: all unique contributing sessions
- `sourceChunkIds`: union of all contributing chunk IDs when derivable
- `startTime`: earliest absolute source timestamp among inputs
- `endTime`: latest absolute source timestamp among inputs
- `durationSeconds`: sum of merged clip durations

### Mixed-Format Merge

- Same provenance rules as same-format merge
- `codec` and `resolution` must describe the final exported output
- when passthrough is not possible, re-encode using the highest quality available
- `durationSeconds` still reflects actual playback duration

---

## Merge Source Scope

M4 merge is source-agnostic and must support:

- saved edited clips from the Clips tab
- raw session media directly
- combinations of raw-session inputs and edited-clip inputs

Raw-session merge entry points must exist in both:

- `SessionDetailView`
- `VideoPlayerView`

Raw-session merge must support:

- whole sessions
- trimmed ranges from sessions

That means merge candidates may come from either:

- exported edited clips already on disk
- player/session-selected ranges that have not yet been persisted as standalone edited clips

---

## Important Constraint

For merged clips, `startTime` and `endTime` may span gaps between original source segments.

That is acceptable.

These fields describe provenance coverage, not continuous playback coverage.

`durationSeconds` remains the authoritative playback length.

---

## Implementation Guidance

When M4 is implemented:

- use this contract for `EditedClip`
- keep UI formatting logic separate from provenance semantics
- do not reinterpret `startTime` and `endTime` as clip-local offsets
- do not compute playback length from timestamp subtraction

---

## Summary

The M4 metadata contract is:

- absolute source timestamps for `startTime` and `endTime`
- actual runtime in `durationSeconds`
- flattened, deduplicated provenance in `sourceSessionIds` and `sourceChunkIds`
- non-destructive edited outputs with preserved traceability back to the original recordings
