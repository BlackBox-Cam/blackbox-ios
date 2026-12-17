# REC-01 — Shared trip lifecycle and recording without media

[Phase 2 guide index](../BlackBox_Phase2_Feature_Implementation_Guide.md) · [PRD](../BlackBox_PRD_Phase2.md) · [Implementation plan](../BlackBox_Phase2_Implementation_Plan.md)

**Existing entry points** — `HomeTabView`, `RecordingCoordinator`, `ActiveSessionViewModel`, `CameraService`, `CaptureEngine`, `RecordingEngine`, `DependencyContainer`, `AppLauncher`, `CrashRecoveryService`.

`ActiveSessionViewModel` currently coordinates most of the trip, including camera, telemetry, timer, chunk rotation and database updates. `AppLauncher` runs crash recovery before building the dependency container. Phase 2 needs a session controller that can run with the recording screen absent. Keep navigation in the coordinators and inject an app-owned trip controller through `DependencyContainer`. Hold media capture behind an interface that only the video mode starts. Inspect boot-time camera configuration and make it lazy or otherwise defer capture setup so a background launch for GPS tracking avoids media permissions, camera/mic configuration and audio-session activation.

| Current state | Event | Result |
| --- | --- | --- |
| Idle | Quick start | Create a trip in the requested mode. The existing video action remains available. |
| Idle | Arm confirmed planned trip | Store the plan and selected mode before enabling monitoring. |
| Armed | Manual start or confirmed start event | Claim the plan once, create one trip and record the actual mode and start reason. Background automatic start uses the no-media mode. |
| Recording | Pause | Stop admitting new trip telemetry and pause media writes where applicable. Flush accepted fixes and finalize the open route section. |
| Paused | Resume | Reopen telemetry and, for video, resume media with a consistent playback timeline. Begin a new route section at the next accepted fix. |
| Recording or paused | Manual stop or confirmed arrival | Close the active trip once, commit remaining trip data, finalize media where present and expose the saved summary. Treat arrival while paused as a proposed policy to verify in design. |
| Armed | Cancel | Clear the persisted armed state and unregister triggers. |
| Starting, stopping or recovering | Duplicate callback or late result | Resolve the existing operation by its trip/plan identity. Verify durable state before applying any deferred result. |

1. Define the mode, requested and actual start behavior, stop reason, durable lifecycle state and time semantics. Preserve actual start/end timestamps separately from active recording duration. Derive active duration from recorded spans and maintain the current active-duration expectations across pauses. Use a monotonic clock for in-process elapsed and dwell timing. Save the wall-clock timestamps and durable bounds required for recovery.
2. Serialize transitions and use a guarded database write to claim each planned start or stop. Recheck state after `await` points. A manual start that wins the race with an automatic callback produces one session and one media-start operation. Repeating the same stop reuses the finalization outcome. Gate video capture at the last responsible moment so a foreground-to-background transition never starts a camera or microphone in the background.
3. Verify the existing Pause defect first. `ActiveSessionViewModel.togglePause()` updates session and timer state, while the active writer currently has its own sample-admission flag. Test manual Pause and the critical-storage pause by inspecting output. Implement a queue-owned media pause that stops frame and audio admission and produces a coherent playback timeline on resume. One implementation candidate is to finalize the current chunk and open a new one when resuming. Keep paused durations out of recorded footage and distance, and preserve normal mute, thermal, camera switching and storage behavior.
4. Give the no-media mode its own lightweight active view with speed, timer, GPS status, Pause/Resume and Stop. Reuse the controller, `LocationService`, `SpeedService` and Summary/History navigation. Hide video actions by actual media availability, including for a recovered video trip with no usable chunks. A denied location permission prevents useful no-media recording and should surface a clear action. An active trip with temporarily missing fixes shows speed as unavailable and retains the valid intervals.
5. Make recovery mode-aware. Reconcile the last committed trace boundary and stored lifecycle state. For video, also reconcile finalized chunks. Use the latest durable evidence relevant to the mode for recovery and mark incomplete coverage. Recovery must be repeatable. Establish protected-data and migration readiness before invoking it. If iOS relaunches the app for an armed trip, rehydrate that state for location handling. Resolve active-trip recovery once and keep background restoration decisions independent of SwiftUI navigation.

**Verify** — Manual quick start, start-on-same-plan races, rapid pause/resume/stop, storage pause, writer frame/audio output, active duration, denied media permissions, zero camera/mic/audio-session calls in no-media mode, force termination and recovery in both modes, zero-chunk histories, and delete through existing screens.

## Related guides

- [Dense GPS trace, encrypted storage and compatibility](GPS_Trace_and_Encryption.md)
- [ROUTE-01 — Planned endpoints, directions and triggers](Planned_Trips.md)
- [Implementation checks across features](Verification.md)
