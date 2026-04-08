# Changelog

All notable changes to this project will be documented in this file.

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
