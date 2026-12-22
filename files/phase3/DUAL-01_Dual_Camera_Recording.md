# DUAL-01 — Simultaneous front and rear recording

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [CaptureEngine](../../BlackBox/Services/CaptureEngine.swift), [CameraService](../../BlackBox/Services/CameraService.swift), [RecordingEngine](../../BlackBox/Services/RecordingEngine.swift), [ActiveSessionViewModel](../../BlackBox/Features/Recording/ActiveSessionViewModel.swift), [TripRecordingMode](../../BlackBox/Models/TripRecordingMode.swift), [VideoChunk](../../BlackBox/Models/VideoChunk.swift), [VideoEditorService](../../BlackBox/Services/VideoEditorService.swift). Current recording owns one video path per chunk. Extend it on the existing trip lifecycle.

## Build sequence

1. Model camera selection separately from Trip Only vs video unless the existing mode API can evolve without changing Phase 2 decoding. Gate the Dual Camera option on AVCaptureMultiCamSession support, the actual front/rear device set, and tested device formats. Revalidate availability before recording. Keep the existing locked/background GPS-only start rule, even if the planned foreground mode is Dual Camera.
2. Prototype two outputs on the existing capture queue and single ownership path. Align both writers to the same capture/host clock and map accepted sample times to the trip timeline. Keep one logical microphone source when audio is enabled, with timestamps and mute policy shared across views. In the live preview show both feeds and any feed that becomes unavailable. Keep orientation and location overlay settings explicit per output.
3. Store finalized chunks with a stable camera role, trip identity, time range and file metadata. Add the legacy single-view default during decoding or migration. Test segment rollover, Pause and Resume across the two writers, with partial finalization isolated to the affected view. If a feed stops, keep the surviving writer running when capture can continue safely. Save playable originals, preserve the trip timeline and location data, and record per-view gaps. Use the recoverable trip save path if capture must end.
4. On Stop, finalize the originals and commit the trip. Queue a recoverable Combined render from the committed source ranges. Render rear footage full-frame with the front feed in an inset and keep one audio track. During a missing interval, show any surviving footage and identify the unavailable view in the Combined video. Preserve overlay and trip timing. Keep the original views independently playable while Combined processes. Publish it atomically and resume on reopen or show Retry when the driver needs to intervene. A retry should produce one Combined artifact for the same inputs and configuration.
5. Route each camera view through [trip review](REVIEW-01_Trip_Media_Review.md), [map playback](PLAY-01_Map_Synced_Playback.md) and [protected clips](CLIP-01_Protected_Clips.md). Share/export only the role selected by the driver. Account for both saved originals, the combined output and peak processing space. Protect needed inputs during the render and release the reservation on completion, failure or cancellation.

## Verification

- Real iPhone tests for camera eligibility, frame rate, orientation, audio, dropped frames, sustained heat and battery. Compare against a single-camera baseline. Record the supported matrix.
- Pause and rollover with a visible synchronized event in both feeds. Check all three outputs after reopening, plus location overlay, mute and correct selection for share/trim.
- Inject writer failure, one-feed loss, low storage, deletion or backgrounding during render, and process termination between file and database commits. Available originals stay playable. Verify the surviving feed continues, Combined identifies the affected view and time, and recovery or retry converges on one Combined file.

[Apple multicamera session](https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession) · [Apple multicamera sample](https://developer.apple.com/documentation/avfoundation/avmulticampip-capturing-from-multiple-cameras)
