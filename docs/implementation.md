# BlackBox — Implementation Notes

**Last updated:** 2026-04-04

This document is a lightweight “where things live” index for the current codebase. It complements `docs/architecture.md` (design) by pointing to the concrete implementation files.

## M1 — Project Setup (Current)

- **App entry + startup container**
  - `BlackBox/App/BlackBoxApp.swift`
  - `BlackBox/App/DependencyContainer.swift`
- **Models**
  - `BlackBox/Models/Session.swift`
  - `BlackBox/Models/LocationPoint.swift`
  - `BlackBox/Models/VideoChunk.swift`
  - `BlackBox/Models/EditedClip.swift`
  - `BlackBox/Models/Loadable.swift`
- **Database**
  - `BlackBox/Protocols/DatabaseManagerProtocol.swift`
  - `BlackBox/Services/DatabaseManager.swift`
- **Service protocols**
  - `BlackBox/Protocols/CameraServiceProtocol.swift`
  - `BlackBox/Protocols/LocationServiceProtocol.swift`
  - `BlackBox/Protocols/SpeedServiceProtocol.swift`
  - `BlackBox/Protocols/StorageServiceProtocol.swift`
  - `BlackBox/Protocols/ThermalMonitorProtocol.swift`
- **Navigation scaffold**
  - `BlackBox/UI/MainTabView.swift`
  - `BlackBox/UI/HomeTabView.swift`
  - `BlackBox/UI/HistoryTabView.swift`
  - `BlackBox/UI/ClipsTabView.swift`
  - `BlackBox/UI/SettingsTabView.swift`
  - `BlackBox/Features/Recording/RecordingCoordinator.swift`
  - `BlackBox/Features/Recording/RecordingDestination.swift`
  - `BlackBox/Features/History/HistoryCoordinator.swift`
  - `BlackBox/Features/History/HistoryDestination.swift`
- **Shared UI**
  - `BlackBox/UI/CardStyle.swift`

## Next (M2)

Camera capture + recording pipeline will be implemented under:

- `BlackBox/Services/` (CaptureEngine, CameraService, RecordingEngine)
- `BlackBox/Features/Recording/` (ActiveSessionViewModel, CameraPreviewRepresentable)

M2 defaults/decisions:
- Recording presets (HEVC primary, H.264 fallback):
  - High: 1080p/30, midpoint cap 5.5 Mbps, avg target 0.75×cap.
  - Standard: 720p/30, midpoint cap 2.2 Mbps, avg target 0.75×cap.
  - Compact (default): 720p/24, midpoint cap 0.9 Mbps, avg target 0.6×cap (PRD-size oriented, daylight-optimized).
- Chunk rotation: 5 minutes default + shorter dev override.
- Prevent auto-lock: `UIApplication.shared.isIdleTimerDisabled` enabled while actively recording.
- HUD overlay: burned into recorded video; speed placeholder `0` until M3.
- Default camera preference: stored in `UserDefaults` (`blackbox.defaultCameraPosition`).
- Active video codec: detected at startup and stored in `DependencyContainer.activeVideoCodec` (also written to `UserDefaults` as `blackbox.activeVideoCodec`).
- Debug validation: ActiveSession auto-starts a test recording and auto-stops after 60s (DEBUG only).
- Storage layout: chunk files are written under `Documents/BlackBox/sessions/{sessionId}/chunks/` (with a fallback to `Documents/Recordings/` if directory creation fails).
- Chunk metadata: when each chunk finalizes, a `VideoChunk` record is persisted via `DatabaseManager.saveVideoChunk(_:)` with the same `sessionId` as the parent `Session`.
- Audio capture: `CaptureEngine` adds a microphone input + audio data output; `RecordingEngine` writes AAC mono at 64 kbps when not muted.
- Dimensions: `CaptureEngine.currentVideoDimensions()` returns the effective preset’s landscape writer canvas.
- Muting: `RecordingEngine` appends silent audio buffers while muted to preserve A/V sync.
- Audio session: `AudioSessionService` configures `AVAudioSession` for recording and reports interruptions so calls can temporarily mute audio.
- Storage layout: `Documents/BlackBox/sessions/{sessionId}/chunks/`, `Documents/BlackBox/clips/`, `Documents/BlackBox/thumbnails/`.

M2 progress:
- `BlackBox/Services/CaptureEngine.swift` (AVFoundation capture engine; strict-concurrency-safe queue isolation; routes capture sample buffers to the active `RecordingEngine` via `Mutex`)
- `BlackBox/Services/CameraService.swift` (@MainActor @Observable wrapper exposing UI-safe state; configures `CaptureEngine` at init, delegates start/stop/toggle, and mirrors the current device-backed zoom state into SwiftUI-friendly properties)
- `BlackBox/Services/HUDOverlayRenderer.swift` (CI/CoreGraphics overlay renderer used in the capture delegate; draws timestamp + speed placeholder onto frames)
- `BlackBox/Services/RecordingQualityPreset.swift` (recording preset definitions: resolution/fps + bitrate behavior: avg < cap)
- `BlackBox/Services/AudioSessionService.swift` (`AVAudioSession` category/options setup for recording; remains the single owner of shared audio-session policy so capture uses `.mixWithOthers` without AVCaptureSession overriding it, exposes interruption reasons so recording no longer auto-mutes just because another app starts playback, and now re-applies the built-in microphone as the preferred input across Bluetooth route changes so phone-connected Bluetooth playback does not suppress recorded mic audio)
- `BlackBox/Services/StorageService.swift` (file system layout + storage accounting; session directory creation; remaining-time estimate; cap enforcement)
- `BlackBox/Services/CrashRecoveryService.swift` (on launch: mark any `active`/`paused` sessions as `completed` using finalized `VideoChunk` metadata)
- `BlackBox/Services/RecordingEngine.swift` (AVAssetWriter engine; `Mutex` flags for `isRecording`/`isMuted`; now back-fills silent audio across timestamp gaps before resumed audio samples are appended so interruptions/muting preserve audio/video timeline alignment)
- `BlackBox/Services/VideoCodec.swift` (HEVC/H.264 detection via VideoToolbox)
- `BlackBox/Features/Recording/CameraPreviewRepresentable.swift` (`UIViewRepresentable` wrapper for `AVCaptureVideoPreviewLayer`; uses AVFoundation’s horizon-level preview rotation for the active camera and aspect-fill framing)
- `BlackBox/Features/Recording/ActiveSessionViewModel.swift` (recording screen state + lifecycle `.task` entrypoint; drives DEBUG chunk rotation every 20s and release rotation every 5 min; centralises idle-timer policy, re-applies the no-auto-lock state on app foreground/active transitions, constrains recording output to `landscapeLeft` / `landscapeRight` capture angles, defaults portrait starts to `landscapeLeft`, keeps the camera-position-aware landscape mapping so front-camera recordings play back with the same orientation seen in the corrected preview, keeps the drive’s initial landscape orientation across camera switches, and no longer forces a pause or finalisation when app/capture interruption notifications fire — the session state is left unchanged while audio interruption handling continues independently)
- `BlackBox/Features/Recording/ActiveSessionView.swift` (ZStack camera UI: preview + HUD matching burned-in overlay + controls; also reacts to auto-completed session IDs from the view model so interruption-driven stops still navigate to Session Summary, and now surfaces a discrete zoom control built from the active device’s supported zoom factors starting at the true device minimum without rounding that floor up)
- `BlackBox/Features/Recording/RecordingTopHUD.swift`
- `BlackBox/Features/Recording/SpeedDisplay.swift` (placeholder `0` until M3)
- `BlackBox/Features/Recording/RecordingControlRail.swift` (was `RecordingBottomControls.swift`)
- `BlackBox/Features/Recording/RecordingZoomControl.swift` (recording-screen zoom selector UI using the active device’s available zoom factors)
- `BlackBox/Models/CameraZoomState.swift` (shared zoom-state model carrying the active device’s supported zoom factors, current zoom factor, and display multiplier)

M3 progress:
- `BlackBox/Services/LocationService.swift` (`@MainActor @Observable` Core Location wrapper with `nonisolated` delegate callbacks bridged back to `@MainActor`; configured for automotive navigation and background location updates)
- `BlackBox/Services/SpeedService.swift` (`@MainActor @Observable` speed conversion service; converts `CLLocation.speed` into km/h by default, can format mph when configured, and tracks the session’s in-memory top speed)
- `BlackBox/App/DependencyContainer.swift` wires `LocationService` and `SpeedService` into `ActiveSessionViewModel` so recording sessions can request permission automatically, start continuous location updates as the screen appears, and track speed throughout the session.
- `BlackBox/Services/CaptureEngine.swift` now reads burned-in HUD speed text from a `Mutex<String>` instead of the M2 placeholder, so the video overlay can safely consume live speed text from the capture queue.
- `BlackBox/Features/Recording/ActiveSessionViewModel.swift` starts `LocationService` updates from `onAppear()`, feeds valid location readings into `SpeedService` during recording, pushes the latest formatted speed text into `CaptureEngine` for HUD burn-in, persists `topSpeedKmh` at each 2-minute checkpoint and on session end, computes `averageSpeedKmh` from persisted `LocationPoint` rows on session teardown (excluding `< 2 km/h`), computes `totalDistanceMetres` by summing `CLLocation.distance(from:)` between consecutive non-estimated points, keeps `currentLocation` live for telemetry tasks, falls back to the last valid GPS fix when `horizontalAccuracy < 0` so estimated points still have usable coordinates, and leaves session state unchanged when app/capture interruption notifications fire while audio interruption handling continues independently.
- `BlackBox/Features/SessionSummary/SessionSummaryViewModel.swift` is now the real M3 summary view model: it loads the completed `Session`, location-point count, and chunk count via `Loadable<Session>`, exposes formatted display strings for the summary metrics, and deletes session storage + database records when the user removes a session.
- `BlackBox/Features/SessionSummary/SessionSummaryView.swift` now renders the M3 summary UI as a presentation layer over `SessionSummaryViewModel`, using view-model-provided metric strings and dismissing back to Home after VM-owned session deletion succeeds.
- `BlackBox/Features/SessionSummary/SessionSummaryMetricCard.swift` provides the reusable metric card used by the summary grid.
- Playback remains intentionally deferred to M4; `BlackBox/Features/Player/VideoPlayerView.swift` is still a placeholder route target at M3 closeout.

M4 references:
- `files/BlackBox_M4_Playback_Editing.md` is the primary implementation guide for playback, trimming, merging, and saved clips.
- `files/BlackBox_M4_Metadata_Contract.md` is the authoritative metadata contract for `EditedClip` semantics during M4 work:
  - `startTime` / `endTime` are absolute source-media timestamps
  - `durationSeconds` is the authoritative playback duration
  - `sourceSessionIds` / `sourceChunkIds` must preserve flattened, deduplicated provenance
  - `filePath` remains absolute
  - merge must support saved edited clips plus raw session media
  - raw-session merge entry points live in both `SessionDetailView` and `VideoPlayerView`
  - raw-session merge supports trimmed ranges too
  - mixed-format merge re-encodes at the highest quality available
- `BlackBox/Features/Player/VideoPlayerRepresentable.swift` provides the M4 `UIViewControllerRepresentable` bridge around `AVPlayerViewController`; it accepts an `AVPlayer`, shows native playback controls, disables Picture in Picture, and avoids redundant player resets during SwiftUI updates.
- `BlackBox/Services/VideoCompositionBuilder.swift` provides the M4 off-main-actor composition builder that concatenates session chunk URLs into a single `AVMutableComposition` timeline for playback and later editing/export flows, using `Task.detached` plus a checked continuation so modern async AVFoundation loading APIs stay Swift-concurrency-clean under strict checking.
- `BlackBox/Features/Player/VideoPlayerViewModel.swift` is the M4 `@MainActor @Observable` playback view model; it now supports both full-session playback and single saved-clip playback, loading either a stitched session composition or a direct clip file URL while exposing shared `Loadable<AVPlayer>` state and formatted header strings for both sources.
- `BlackBox/Features/Player/VideoPlayerView.swift` is now the real M4 player screen: full-screen black presentation, session date + duration header, close/trim/share toolbar actions, and `VideoPlayerRepresentable` playback content driven by the view model’s `.task`-started loading flow.
- `BlackBox/Features/Player/TrimView.swift` now hosts the VM-backed M4 trim sheet: draggable start/end selection bar, live duration and estimated file-size summary, exporting overlay, error alert, and cancel/save actions.
- `BlackBox/Features/Player/TrimViewModel.swift` is the M4 `@MainActor @Observable` trim flow model; it loads the source session/chunks/composition, tracks selected trim fractions, computes source-aligned `EditedClip` metadata, and persists the exported clip after a successful export while exposing real progress text for the trim overlay.
- `BlackBox/Services/VideoEditorService.swift` now provides both M4 trim-export paths: `.passthrough` `AVAssetExportSession` remux first, with `.presetHighestQuality` fallback for non-keyframe cuts, plus progress updates driven by `AVAssetExportSession.states(updateInterval:)` while writing absolute clip files into `BlackBox/clips/`.
- `BlackBox/Features/Clips/SavedClipsViewModel.swift` is the first M4 Clips view model: it loads `EditedClip` rows through `Loadable<[EditedClip]>`, owns merge-selection mode and selected clip IDs, and exposes `selectedClips`, `canMerge`, and the dynamic merge button title for the bottom action bar.
- `BlackBox/Features/Clips/SavedClipsViewModel.swift` now also owns the first merge execution path for M4: same-format clip validation, passthrough merge progress, flattened provenance persistence for merged `EditedClip` records, and clip-list refresh after a successful merge.
- `BlackBox/Features/Clips/SavedClipsViewModel.swift` now also generates clip thumbnails off the main actor with `AVAssetImageGenerator`, reuses cached thumbnail files from `BlackBox/thumbnails/` through `StorageService`, persists new JPEG thumbnails back into that directory, and formats each clip’s duration, file size, and type badge text for the list presentation.
- `BlackBox/Features/Clips/SavedClipsView.swift` replaces the placeholder Clips screen with a VM-backed scrollable list that shows per-clip thumbnails, duration, file size, and trimmed/merged badges, while retaining merge-selection mode, per-row checkmarks, toolbar Merge/Cancel actions, bottom `Merge (N)` button, merge progress overlay, and merge error alerts.
- `BlackBox/Features/Clips/ClipsCoordinator.swift` and `BlackBox/Features/Clips/ClipsDestination.swift` now own the Clips navigation path for playback, and `BlackBox/UI/ClipsTabView.swift` routes clip row taps into `VideoPlayerView` using `DependencyContainer.makeVideoPlayerViewModel(clipId:)`.
- `BlackBox/Features/Clips/SavedClipsView.swift` and `BlackBox/Features/Clips/SavedClipsViewModel.swift` now also implement confirmed swipe-to-delete for saved clips, removing the persisted clip file, database row, cached thumbnail, and in-memory list/selection state through `StorageService.deleteClipData(clipId:filePath:)`.
- `BlackBox/Services/VideoEditorService.swift` now also exposes the M4 merge export path, using `AVMutableComposition` + `.passthrough` for matching formats and `.presetHighestQuality` for mismatched inputs while reusing the same async export progress reporting into `BlackBox/clips/`.
- `BlackBox/Services/StorageService.swift` and `BlackBox/Protocols/StorageServiceProtocol.swift` now expose thumbnail read/write helpers for `BlackBox/thumbnails/`, allowing Saved Clips thumbnails to be cached on disk and cleaned up alongside clip storage.
- `BlackBox/App/DependencyContainer.swift`, `BlackBox/UI/HomeTabView.swift`, and `BlackBox/UI/HistoryTabView.swift` now route player destinations through `makeVideoPlayerViewModel(sessionId:)` so navigation uses the M4 VM-backed player instead of the old placeholder screen.
- `BlackBox/UI/HomeTabView.swift`, `BlackBox/UI/HistoryTabView.swift`, `BlackBox/Features/History/HistoryCoordinator.swift`, and `BlackBox/Features/History/HistoryDestination.swift` now wire the real `TrimView` sheet into both Home and History session playback flows, replacing the remaining trim placeholder path in M4.
- `BlackBox/Features/Player/VideoPlayerView.swift` and `BlackBox/Features/History/SessionDetailView.swift` now expose raw-session merge entry points, and `BlackBox/Features/Player/SessionMergeEntryView.swift` provides the temporary merge-entry sheet routed from the Home and History coordinators until the source-agnostic merge execution flow is implemented.
- `BlackBox/Models/MergeCandidate.swift` now defines the shared M4 merge domain for both saved edited clips and raw-session ranges, while `BlackBox/Features/Player/SessionMergeEntryViewModel.swift` converts a session plus its chunks into a source-agnostic raw-session merge candidate with whole-session and trimmed-range modes.
- `BlackBox/Features/Player/SessionMergeEntryViewModel.swift` now also executes raw-session and mixed-source merges by resolving raw whole-session candidates to chunk URLs, materializing trimmed raw ranges through the existing trim exporter when needed, combining them with selected saved clips, and exporting the merged result through `VideoEditorService`.
- `BlackBox/Services/VideoEditorService.swift` now also inspects exported merged assets to derive actual output codec and presentation resolution, and both merge persistence paths now store those real output values instead of placeholder metadata.
- `BlackBox/App/DependencyContainer.swift`, `BlackBox/Features/Clips/SavedClipsView.swift`, `BlackBox/Features/Clips/SavedClipsViewModel.swift`, and the clip-producing trim/merge view models now share a small clips-library refresh controller so the Saved Clips screen reloads automatically after new trimmed or merged clips are persisted, even when the Clips tab remains mounted.

M5 clarified implementation decisions:
- `files/BlackBox_M5_Sharing_UI.md` remains the primary guide, with the following project-level clarifications agreed before implementation work starts:
  - Sharing uses one reusable share-confirmation surface across Session Summary, Video Player, Saved Clips, and the upgraded History detail flow.
  - Saved Clips sharing/export uses a context menu plus an additional direct affordance where appropriate.
  - `SessionDetailView` is in scope for M5 upgrade work and is expected to become a real detail screen, not remain a placeholder.
  - Home relies on tab navigation for moving to History / Clips / Settings; M5 Home does not need extra navigation shortcuts for those tabs.
  - Settings should follow the repo’s MVVM-oriented guidance rather than forcing the older guide snippet literally where that would conflict with current project patterns.
  - Storage cap settings expand beyond the original fixed options: default is `20 GB`, users can choose a broader cap range, and users can also choose no cap.
  - Storage cleanup policy is explicitly user-configurable in Settings with these options:
    - `Off`
    - `Delete oldest sessions first`
    - `Delete largest edited clips first`
    - `Delete oldest edited clips first`
  - The default cleanup policy is `Delete largest edited clips first`.

M5 progress:
- `BlackBox/Services/ShareService.swift` now provides the M5 sharing/export bridge as an `@MainActor @Observable` service with `share(fileURL:)` and `exportToFiles(fileURL:)` intents, stale-path resolution, temporary merged-session cleanup, and topmost-controller UIKit presentation after SwiftUI sheet dismissal.
- `BlackBox/UI/MainTabView.swift` still mounts `SharePresenterView` once at the app-shell level, but the actual share/export controllers are now presented from the active topmost UIKit controller instead of the earlier hidden-host path.
- `BlackBox/App/DependencyContainer.swift` now instantiates and shares `ShareService`, `AppSettings`, `SessionLibraryRefreshController`, and the supporting media/storage helpers across the app.
- `BlackBox/UI/ShareConfirmationView.swift` now provides the reusable M5 share-confirmation sheet, showing the file name, duration, and file size with a warning banner for files larger than `50 MB`.
- `BlackBox/Features/Recording/RecordingDestination.swift` now carries a typed `ShareConfirmationItem` sheet payload, and `BlackBox/UI/HomeTabView.swift` now renders the real confirmation UI instead of the earlier share placeholder.
- `BlackBox/Features/SessionSummary/SessionSummaryViewModel.swift` and `BlackBox/Features/Player/VideoPlayerViewModel.swift` now expose typed share-confirmation metadata for session and clip playback sources, while their corresponding views forward share taps using `ShareConfirmationItem` instead of untyped callbacks.
- `BlackBox/UI/HomeTabView.swift`, `BlackBox/UI/HistoryTabView.swift`, and `BlackBox/UI/ClipsTabView.swift` now wire share actions from Session Summary, Video Player, and Saved Clips into the shared confirmation sheet and ultimately into `ShareService`.
- `BlackBox/Features/Clips/SavedClipsView.swift` now exposes both a direct swipe share action and a clip-row context menu share action, matching the agreed M5 Saved Clips affordance.
- `BlackBox/Services/ShareService.swift` and `BlackBox/Services/VideoEditorService.swift` now reconcile segmented raw-session sharing by resolving session share requests into a temporary merged MP4 before presenting the share sheet or Files export flow.
- `BlackBox/Features/Home/HomeViewModel.swift` now provides the M5 Home dashboard state as an `@MainActor @Observable` model backed by `Loadable<Session?>`, loading the most recent session and current BlackBox disk usage via `.task`.
- `BlackBox/App/DependencyContainer.swift` now also owns a shared `SessionLibraryRefreshController`, and `BlackBox/Features/Home/HomeView.swift` plus `BlackBox/UI/HomeTabView.swift` use that controller to refresh Home whenever a session is completed or deleted anywhere in the app.
- `BlackBox/Features/Home/HomeView.swift` now replaces the placeholder home screen with the real dashboard: start-recording hero button, tappable last-session summary card that routes into session details, and storage-usage card with a cap-aware progress bar and near-full warning state.
- `BlackBox/UI/HomeTabView.swift` now constructs and injects `HomeViewModel` through the MVVM-C app shell, wires the Home last-session card into `SessionDetailView`, and invalidates the shared session-library refresh controller after completed recordings and summary dismissals.
- `BlackBox/Features/History/SessionHistoryViewModel.swift` now provides the M5 history list state as an `@MainActor @Observable` model backed by `Loadable<[Session]>`, with async loading plus session deletion through `StorageService` and `DatabaseManager`.
- `BlackBox/Features/History/SessionHistoryView.swift` now replaces the placeholder history screen with the real scrollable session list, including tap-to-open navigation, swipe-to-delete, edit-mode multi-select bulk delete, empty/error loading states, and a bottom safe-area bulk-delete action that stays above the tab bar while selection mode is active.
- `BlackBox/Features/History/SessionHistoryViewModel.swift` and `BlackBox/Features/History/SessionDetailViewModel.swift` now invalidate the shared session-library refresh controller after deleting sessions so Home’s last-session card and storage summary stay current.
- `BlackBox/Features/History/SessionDetailViewModel.swift` now provides the M5 History detail state as an `@MainActor @Observable` model backed by `Loadable<Session>`, exposing the session metrics and share-confirmation metadata needed by the upgraded detail screen.
- `BlackBox/Features/History/SessionDetailView.swift` now replaces the remaining placeholder History detail screen with a real metric summary plus Play, Share, Merge, and Delete actions, and `BlackBox/App/DependencyContainer.swift` plus `BlackBox/UI/HistoryTabView.swift` now inject both History view models through the existing History coordinator flow while recreating the History list after detail-driven deletion.
- `BlackBox/Features/Settings/SettingsView.swift` now replaces the placeholder settings screen with the real M5 SwiftUI `Form`, using `@AppStorage` for recording resolution, speed unit, default camera, record-audio preference, storage cap, auto-cleanup, cleanup policy, and appearance.
- `BlackBox/Features/Home/HomeViewModel.swift` now treats an absent `storageCapGB` preference as the agreed default `20 GB`, while preserving explicit `No Cap` state when Settings stores `0`.
- `BlackBox/Services/StorageService.swift` is now database-backed for M5 auto-cleanup, enforcing the storage cap after chunk finalization by deleting persisted media through both file-system cleanup and database deletion rather than removing session folders only.
- `BlackBox/Features/Recording/ActiveSessionViewModel.swift` now triggers `storageService.enforceStorageCapIfNeeded(...)` immediately after each finalized `VideoChunk` is saved, excluding the currently active session from cleanup during recording.
- `BlackBox/Services/StorageService.swift` also reconciles the earlier M5 cleanup-policy decision by honoring the stored `cleanupPolicy` preference: oldest sessions, largest edited clips, oldest edited clips, or off; `No Cap` bypasses cleanup entirely.
- `BlackBox/UI/Theme.swift` now defines the first shared M5 theme palette and preferred-color-scheme helper, centralizing the app’s accent color, warning color, card material, and dark-by-default appearance behavior.
- `BlackBox/App/BlackBoxApp.swift` now applies the preferred color scheme reactively from the stored `appearance` preference instead of hardcoding dark mode, while `BlackBox/Features/Settings/SettingsView.swift` now exposes the agreed immediate-apply `Light Mode` toggle.
- `BlackBox/UI/TouchTarget.swift` now centralizes the M5 touch-target audit rules with shared `48×48 pt` and recording-specific `56×56 pt` minimums, and the explicit button surfaces in Session Summary, Player, Trim, Merge, Clips, History detail/list, Share Confirmation, and recording controls now opt into those minimums.
- Coordinator-flow audit for M5 confirms the currently wired navigation paths already satisfy the required acceptance flows without further code changes: `Home → Active Session → Session Summary → Video Player → Trim`, `History → Session Detail → Video Player`, `Clips → Video Player`, and Settings appearance changes still apply immediately through the app-shell `@AppStorage` theme binding.
- `BlackBox/Models/StorageWarningState.swift` now centralizes the M5 storage warning thresholds, and `BlackBox/Services/StorageService.swift` now exposes shared remaining-capacity and warning-state helpers so Home and active recording use the same `< 500 MB` warning and `< 100 MB` critical logic.
- Recording storage reserves 5 GB using the app’s existing storage units. Settings filters presets to the remaining whole-GB budget, and storage checks persist a lower positive cap when the selected cap no longer fits. Zero remains the No limit preference. A shared trip-start check blocks new video and GPS-only trips at or below the reserve while saved drives and Settings stay available.

- `BlackBox/Features/Home/HomeViewModel.swift` and `BlackBox/Features/Home/HomeView.swift` now surface the storage bar with an explicit low-storage warning banner keyed off remaining managed bytes rather than a generic percentage-only warning.
- `BlackBox/Features/Recording/ActiveSessionViewModel.swift` and `BlackBox/Features/Recording/ActiveSessionView.swift` now check storage state after recording starts and after each finalized chunk, show warning/critical banners during recording, and auto-pause the active session when storage drops below the critical threshold.
- `BlackBox/App/AppSettings.swift` now mirrors the persisted Settings keys into a reactive `@Observable` app-wide settings surface, and `BlackBox/UI/MainTabView.swift` now reapplies those settings through `DependencyContainer` whenever the stored preferences change.
- `BlackBox/App/DependencyContainer.swift`, `BlackBox/Services/CameraService.swift`, `BlackBox/Services/CaptureEngine.swift`, and `BlackBox/Services/SpeedService.swift` now reconcile the previously stale singleton services so camera position, recording preset, and speed-unit behavior update without requiring an app relaunch.
- `BlackBox/Features/Home/HomeView.swift` now refreshes its dashboard when settings change, `BlackBox/Features/SessionSummary/SessionSummaryViewModel.swift` now formats speeds using the current speed-unit preference, and `BlackBox/Features/Recording/ActiveSessionViewModel.swift` now starts new sessions with the latest `recordAudio` preference instead of keeping the original launch-time value.
- `BlackBox/Services/MediaPathResolver.swift` now centralizes stale media-path recovery across the app, resolving persisted `VideoChunk` and `EditedClip` file paths against the current `Documents/BlackBox/sessions/{sessionId}/chunks/` and `Documents/BlackBox/clips/` layouts plus the legacy `Documents/Recordings/` fallback.
- `BlackBox/Features/Player/VideoPlayerViewModel.swift` now uses the shared media-path resolver for both raw-session playback and saved-clip playback, directly playing single-chunk sessions without a composition hop and returning specific unavailable-media errors only when no playable file can be resolved.
- `BlackBox/Features/Player/SessionMergeEntryViewModel.swift`, `BlackBox/Features/Player/TrimViewModel.swift`, `BlackBox/Features/Clips/SavedClipsViewModel.swift`, `BlackBox/Services/ShareService.swift`, and `BlackBox/Services/StorageService.swift` now all use the shared media-path resolver so merging, trimming, thumbnail generation, clip deletion, and sharing/export all recover stale persisted media paths consistently instead of depending on one-off fallback logic.
- `BlackBox/Services/ShareService.swift` now presents `UIActivityViewController` and `UIDocumentPickerViewController` from the active topmost UIKit controller after yielding past SwiftUI sheet dismissal, avoids the earlier hidden-host presentation path that failed to show the popover, and resolves file URLs with `resolvingSymlinksInPath()` plus `standardizedFileURL` immediately before share/export presentation.
- `BlackBox/UI/HomeTabView.swift`, `BlackBox/UI/HistoryTabView.swift`, and `BlackBox/UI/ClipsTabView.swift` now handle share failures with explicit `do/catch` blocks and show a `Share Failed` alert instead of silently swallowing errors from `ShareService`.
- `BlackBox/Services/VideoEditorService.swift` now applies `URLFileProtection.completeUntilFirstUserAuthentication` to exported trimmed, merged, and share-generated media files, and `BlackBox/Features/Recording/ActiveSessionViewModel.swift` applies the same protection to finalized recording chunks before they are persisted for later playback, share, and export flows.
- `BlackBox/Services/ShareService.swift` now tracks request-scoped temporary merged session exports under `URL.temporaryDirectory/BlackBoxShares` and deletes them after the share sheet finishes, after the Files export picker completes or is cancelled, and immediately on presentation or export failure; `BlackBox/Services/VideoEditorService.swift` now also removes failed partial exports so temporary or aborted output files do not accumulate on disk.
- `BlackBox/Services/CaptureEngine.swift`, `BlackBox/Services/CameraService.swift`, `BlackBox/Features/Recording/ActiveSessionViewModel.swift`, and `BlackBox/Features/Recording/RecordingZoomControl.swift` now expose device-backed zoom options using AVFoundation’s UI-facing `displayVideoZoomFactorMultiplier`, so ultra-wide-capable devices surface `0.5×` as the lowest option instead of incorrectly clamping the displayed floor up to `1×`.

M6 clarified implementation decisions:
- Thermal throttling falls back to the `Compact` preset (`720p / 24 fps`) when the device reaches `.serious` thermal state.
- When thermal pressure recovers, capture should first attempt to restore the exact pre-throttle device format and frame duration; if that metadata is unavailable, restore the prior preset semantics instead.
- iOS `.critical` thermal state does not auto-stop recording. It presents an in-session alert and may be shown again after recovery if the device later re-enters a new critical episode.
- Thermal warning UI is broader than the recording screen: Home, History, and Settings should surface dismissible thermal/system-pressure banners sourced from shared app-wide state.
- Capture interruptions caused by system pressure should be treated as an escalated, user-visible warning state in addition to normal logging.

M6 progress:
- `BlackBox/Models/ThermalWarningState.swift` now defines the shared M6 warning-episode model used for app-wide thermal and system-pressure UX, carrying the warning kind plus episode identity needed for per-episode dismissal and later reappearance.
- `BlackBox/Services/ThermalMonitor.swift` now implements the first thermal service as an `@MainActor @Observable` type conforming to `ThermalMonitorProtocol`, using `NotificationCenter.notifications(named:)` with a stored task for `ProcessInfo.thermalStateDidChangeNotification` updates.
- `BlackBox/Protocols/ThermalMonitorProtocol.swift` and `BlackBox/Services/ThermalMonitor.swift` now expose shared app-wide warning state and episode controls (`activeWarningState`, `shouldShowAppWideWarning`, dismiss, and system-pressure episode hooks) so later M6 tasks can wire banners without duplicating warning logic in feature view models.
- `BlackBox/App/DependencyContainer.swift` now instantiates and owns `ThermalMonitor`, making the service available for the upcoming recording-flow and app-wide thermal-warning wiring tasks.
- `BlackBox/Services/CaptureEngine.swift` now owns the M6 thermal throttle path on `sessionQueue`, logging throttle transitions, dropping transient frames during format swaps, falling back to the fixed `Compact` capture configuration on thermal elevation, and restoring the exact pre-throttle device format/frame durations when available before falling back to preset-level restoration.
- `BlackBox/Features/Recording/ActiveSessionViewModel.swift` now injects `ThermalMonitor`, synchronizes the initial thermal state before recording starts, observes later `shouldThrottle` changes with a cancellable task, and forces a chunk rotation on thermal transitions so new recording engines inherit the post-throttle capture dimensions and effective preset safely.
- `BlackBox/Features/Recording/ActiveSessionViewModel.swift` now also escalates capture interruptions caused by system pressure into the shared `ThermalMonitor` warning state, clearing that episode when the interruption ends or the recording flow tears down so later UI tasks can consume a real user-visible system-pressure source instead of log-only events.
- `BlackBox/Features/Recording/ActiveSessionView.swift` and `BlackBox/Features/Recording/ActiveSessionViewModel.swift` now surface the first M6 critical thermal UX: a recording-only SwiftUI alert recommending session end or phone repositioning, shown once per critical episode and reset after the device cools below the warning threshold.
- `BlackBox/Features/Home/HomeViewModel.swift`, `BlackBox/Features/Home/HomeView.swift`, and `BlackBox/App/DependencyContainer.swift` now wire the shared `ThermalMonitor` warning state into Home, presenting a dismissible app-wide thermal/system-pressure banner that reappears only for later warning episodes.
- `BlackBox/Features/History/SessionHistoryViewModel.swift`, `BlackBox/Features/History/SessionHistoryView.swift`, `BlackBox/Features/History/SessionDetailViewModel.swift`, and `BlackBox/Features/History/SessionDetailView.swift` now wire the same shared warning episodes into both History surfaces, presenting matching dismissible thermal/system-pressure banners on the list and detail screens.
- `BlackBox/Features/Settings/SettingsViewModel.swift`, `BlackBox/Features/Settings/SettingsView.swift`, `BlackBox/UI/SettingsTabView.swift`, and `BlackBox/App/DependencyContainer.swift` now complete the app-shell warning rollout by presenting the shared dismissible thermal/system-pressure banner inside the Settings form.
- `BlackBox/UI/ThermalWarningBanner.swift` now extracts the duplicated thermal/system-pressure banner view from Home, History, and Settings into one reusable shared component.
- `BlackBox/Protocols/ThermalWarningPresenting.swift` now extracts the repeated `ThermalMonitor` banner-state access and dismiss glue from Home, History, and Settings view models into a shared `@MainActor` protocol extension.
- `BlackBox/UI/DisplayFormatting.swift` now centralizes repeated distance and session-duration formatting used by Home, History, Session Detail, and Session Summary.
- `BlackBox/Features/Recording/ActiveSessionViewModel.swift` now guards idle-timer ownership with a per-recording owner ID so stale/deinitialized recording view models cannot re-enable screen sleep underneath the currently active recording session.
- `BlackBox/Features/Merge/` replaces the old merge-entry sheet and the Clips merge-selection mode with the designed five-step merge flow: `MergeFlowView` (full-screen cover with its own `NavigationStack`), `MergeSelectView` (Choose), `MergeReviewView` (Review, with `MergeReviewTimeline`, `MergePartRow` drag-to-reorder and `MergeReviewPreview`), `MergeTrimPartView` + `MergePartTrimViewModel` (Trim a part), `MergeProgressView` (Merging) and `MergeFlowViewModel` owning the state. Coordinators expose `mergeFlow: MergeFlowRequest?` and `showMergedClip(clipId:summary:)`; History and Home gained a `.clipPlayer` destination and Clips' `.videoPlayer` carries an optional `MergedClipSummary`.
- `BlackBox/Models/MergeSource.swift`, `MergeSourceFilter.swift`, `MergeMedia.swift`, `MergePart.swift`, `MergeSegment.swift` and `MergedClipSummary.swift` model the merge; `BlackBox/Services/MergeMediaResolver.swift` measures each source's files and `BlackBox/Services/MergeCompositionBuilder.swift` joins trimmed segments for both preview and export. `VideoEditorService.exportComposition` exports the joined composition and removes the partial file when cancelled.
- `BlackBox/Features/Player/TrimTimelineView.swift`, `TrimHandle.swift`, `TrimPreview.swift` and `TrimFilmstrip.swift` were split out of `TrimView.swift` so Trim and Merge's Trim-a-part share them. `PlayerScrubber` can draw a merged clip's parts in their colours, and `VideoPlayerView` shows the "Merged and saved to Clips" banner and `MergedClipPartsCard` when given a `MergedClipSummary`.
- Removed `SessionMergeEntryView`, `SessionMergeEntryViewModel`, `MergeCandidate` and the Clips merge-selection mode.
- `EditedClip.mergeParts` (nullable JSON of `MergedClipSummary`) is saved with each merged clip; `DatabaseManager.addMissingColumns()` adds the column to existing databases. `VideoPlayerViewModel.mergeSummary` reads it, so the coloured scrubber, "Merged clip" header and "Made from N parts" card show whenever a merged clip opens (the "Merged and saved to Clips" banner only right after merging).
- Clip players now offer Trim, Share (accent) and Delete (`PlayerToolButton.Tone`). `TrimViewModel(clipId:)` trims a saved clip into a new clip (always tagged `trimmed`; a cut of a merged clip keeps the merged span, and `VideoPlayerViewModel` only shows real time and speed when a clip's span matches its length), presented through `ClipsSheet.trim`, `HistorySheet.trimClip` and `RecordingSheet.trimClip`; `VideoPlayerViewModel.deleteClip()` removes the file, thumbnail and record, then the host pops via `closeDeletedClip()`.
- Launch and loading screens from the design. `Info.plist`'s `UILaunchScreen` shows the logo mark (`LaunchMark`, an SVG imageset with light and dark variants) centred on `Surface`; the generated launch screen setting was removed from the project. `BlackBox/App/AppLauncher.swift` then starts the app in the steps `Models/LaunchStep.swift` lists (open drives and crash recovery, check storage, build `DependencyContainer(database:)`) and keeps the loading screen up for at least `LaunchLogoView.drawDuration` (1.95s) on the first attempt, unless Reduce Motion is on. `BlackBox/UI/Launch/LaunchView.swift` puts the full logo exactly over the launch image, draws the wordmark in (`LaunchLogoView`, outlines in `BlackBoxLogoOutlines`), shows the steps (`LaunchStepRow`, `LaunchStepSpinner`) if starting takes longer, and on failure shows "BlackBox couldn’t start" with Try again. New tokens: `Palette.logoInk`, `Icon.alert`. `AppLauncher.failure` is a `LaunchFailure`: a locked keychain and a missing or unreadable route key each have their own title, message and icon.

- First run and permission screens from the Phase 2 design. `FirstRunView` has five steps built from `SetupOptionRow` and `VideoOverlayPreview`; the last step shows what was actually allowed. In `HomeTabView`, every trip start goes through `beginTrip`. It shows `AccessOffDialog` when location is denied, and `LocationPermissionPrimer` as a full-screen cover when location has not been asked for. Continue asks iOS, then starts the trip. `LocationOnVideoNotice` replaces the "Location on video" alert. It is a sheet sized to its content and is shown once, while location on video is on and not yet acknowledged. "Record trip only instead" starts a plain trip and also counts as seen.
- The recording screen follows the updated landscape design. `ActiveSessionView` locks to landscape while it's on screen (`App/OrientationLock.swift`, read by `App/AppDelegate.swift` through `@UIApplicationDelegateAdaptor`) and lets the phone turn freely again when it goes. Footage fills the left with the HUD over it (status and Muted/GPS pills top, camera hint top centre, banner under them at most 380pt wide, speed panel and zoom above the timestamp and `SegmentStatusPill`); `RecordingControlRail` (Mute, Stop, Pause) fills a 140pt rail on the right. `UI/InterfaceOrientationReader.swift` tells which side the camera cutout is on, and the rail widens to keep Stop clear of it only when it's on the rail's side. Warm and storage-low banners can be dismissed until their condition ends (`RecordingAlertBanner.Kind`). The overheating and storage-full dialogs use `AlertDialogCard(layout: .wide)` with `.blackBox(_, compact: true)` buttons side by side. The back button shows only before recording starts.

## Phase 2 M0 baseline

The [M0 baseline](phase2-m0-baseline.md) records the Phase 1 build, upgrade and GPS fixtures, Pause behavior, and Ghana OSRM smoke checks.

### Recording Pause

`ActiveSessionViewModel` detaches and finalizes the writer through `CaptureEngine`'s data-output queue on manual or critical-storage Pause. Resume waits for finalization and opens a new chunk using the current recording configuration. Stop waits for any Pause or rotation finalization before calculating session totals. Active elapsed time uses a monotonic clock and retains partial seconds across pauses. The view model skips paused checkpoints and excludes cross-pause checkpoint pairs from the saved distance. A writer stopped before its first frame produces no media entry.

## Phase 2 M1 — Checkpoint encryption foundation

`LocationCheckpointCipher` seals and opens the legacy checkpoint fields with AES-GCM and verifies the trip and checkpoint identity on read. `LocationEncryptionKeyStore` uses separate operations for opening an existing encrypted store and provisioning a key for an unencrypted store. Startup now opens and migrates the database off the main actor before crash recovery. Existing checkpoint reads and writes use the encrypted adapter, and deleting a session cascades to its checkpoints. The shared trip lifecycle remains part of M1.

The migration was exercised with the Phase 1 fixture in a local macOS GRDB harness using an in-memory substitute for Keychain. It preserved all four checkpoints, both sessions, the video chunk and clip provenance. The harness covered WAL conversion, a simulated cleanup-pending restart, refusal to open with a missing key, checkpoint replacement, cascade deletion, and rollback followed by a successful retry. It found no fixture coordinate bytes in the database or remaining SQLite sidecar. Physical-device file protection, backup/restore, and actual process termination remain release checks.

## Phase 2 M1 — Trip ownership

The video entry point claims a trip through the shared `TripController` before starting location or media services. The controller guards duplicate start and Stop claims by session ID and serializes Pause, Resume, speed checkpoints, and completion snapshots. A failed or cancelled start before the writer opens releases the claim and removes the empty session record and its managed directory. The recording view model still owns sensor orchestration and the elapsed-time spans for this flow. Planned starts, mode-aware recovery, and the no-media flow remain to be wired.

The Xcode build and a local GRDB lifecycle harness passed. The harness covered concurrent start claims, duplicate Stop, overlapping Pause and telemetry writes, completion after an injected write failure, late updates after completion, and discarding an unstarted trip.

## Phase 2 M1 — Durable timing and recovery

Session schema upgrades retain existing metrics and interpret legacy sessions as video with unknown start and stop reasons. New trips store actual mode, start and stop reasons, and active duration from monotonic recording spans. Pause, Resume, and the periodic recording checkpoint persist progress. Summary, History, and Home report the saved active duration with the legacy wall-clock fallback.

Recovery records an interrupted stop and uses the latest durable boundary available from session progress, encrypted checkpoints, and finalized video chunks. No-media recovery reads session progress and checkpoints. For video with known active timing, finalized nonoverlapping chunk spans can extend the saved duration. Recovery preserves stored distance and speed values and runs once per unfinished session. The no-media entry point and planned-trip start and arrival handling remain to be wired.

The Xcode build and a local GRDB fixture check passed. The check covered legacy defaults, fractional active duration, Pause checkpoint durability, mode-specific recovery evidence, and an identical result after repeated recovery. Real-device interruption and file-protection checks remain pending.

## Phase 2 M1 — Deferred media setup

App launch loads settings and leaves the camera, microphone, and encoder probe idle. Settings applied before the first video drive update the camera preference without constructing an AVFoundation capture session. Video preview can create the empty session, and video startup requests camera authorization before configuring its inputs and outputs. Camera denial or a missing camera shows a recording error and releases the unstarted trip.

If Record Audio is enabled, startup checks microphone authorization and attaches audio input and output only when the microphone is available. The recording continues without audio if access is denied or the microphone is unavailable. A later video drive with Record Audio disabled removes any audio inputs and outputs left configured by an earlier drive. The codec is resolved and cached when the first video screen is constructed.

An Xcode snippet verified that applying camera settings at launch leaves the capture engine uninitialized and that preview access creates a session with no inputs or outputs. Physical-device camera and microphone permission transitions remain to be verified.

## Phase 2 M2 — Encrypted GPS trace capture

The video flow consumes ordered Core Location fixes while recording. The trace sampler targets two-second spacing at higher speeds and five seconds at lower speeds, retaining course changes, movement transitions, and meaningful endpoints. Stale, duplicate, inaccurate, and implausible fixes are rejected. Pause and unresolved GPS gaps create route boundaries. The existing speed display and 60-second checkpoint stream continue to run independently.

The recorder holds up to 128 accepted fixes in memory. It attempts to flush after 15 seconds, after 32 fixes, at Pause, and at Stop. Failed writes retain their batch and sequence for retry. Buffer loss or fixes still pending after Stop mark the session trace incomplete. Recovery uses the latest saved trace fix as durable evidence and marks interrupted traces incomplete.

SQLite stores ordered batches with a cascading session reference. The shared AES-GCM envelope binds each batch to its record kind, session, and sequence. The existing checkpoint envelope remains compatible. The trace is available for route map work. Speed metrics still use the existing paths.

A local GRDB replay harness checked the synthetic GPS fixtures, legacy checkpoint decoding, ordered writes, exact retries, recovery, and session deletion. The recorder probe verified a Pause flush, retry of an injected write failure on Stop, and incomplete coverage after a dropped update. On-device capture rates, long-drive storage, and battery impact remain unverified.

## Phase 2 M2 — Distance from the recorded trace

`TripDistanceAccumulator` adds geodesic legs between retained fixes in each section. Pause and GPS-gap boundaries split the route, and the sampler retains the point before a significant turn to preserve the driven corner. Two consistent stationary fixes can establish a measured zero. Sparse traces present distance as unavailable, and unresolved GPS gaps or lost fixes mark useful distance as partial.

The recording HUD uses accepted fixes as they arrive. Stop saves distance from the batches that reached storage, and recovery replays the same reducer over those batches. Home, Summary, and History use saved coverage and preserve the historical distance on rows without the new field. A local GRDB replay checked straight drives, bends, detours, loops, stationary drift, pauses, GPS outages, invalid jumps, and live versus stored distance after a failed write and retry. Road measurements and the route map remain separate verification and implementation work.

## Phase 2 M2 — Recorded route maps

Session Summary and History detail share the recorded route card. GPS fixes split into separate lines at recorded pauses and gaps. The map fits the route on first display, supports pan and zoom, and offers a recenter control. Separate start and end markers select the original fixes, and a one-fix drive has one marker. Nearby map taps and point navigation show the fix timestamp, coordinates, and speed in the selected unit.

The route loader decrypts through GRDB and simplifies only the rendered geometry. Legacy drives use trusted saved checkpoints, split at estimated fixes and long gaps, and keep their original distance. Route loading and failure do not block drive metrics. Geometry comes from local drive data and MapKit supplies the basemap. Planned-route overlays and on-device offline basemap checks remain pending.

The route replay checked legacy fallback, empty and single-fix routes, gap boundaries, original point lookup, cancellation, and a 640-fix route. An interactive iPhone simulator preview rendered both route sections and their endpoint markers.

## Phase 2 M3 — GPS-only recording

Home offers GPS-only recording alongside the existing video quick start. Location authorization is required before claiming a GPS-only drive. The app-owned tracking controller uses the shared trip, location, speed, and trace services. It has no camera or microphone dependency and creates no media. The tracking screen shows active time, current speed, GPS status, and distance, with Stop. An unavailable speed appears as unavailable, and a failed final save can be retried from the GPS-only screen.

The trip-only screen follows the Phase 2 TripActive design. `LiveTrackingMap` fills the screen and follows the latest fix. It draws the recorded trace in `accent`, the planned route dashed behind it, and the start, destination and current position with `RouteStartMarker`, `RouteEndMarker` and `RoutePositionMarker`. `TripDestinationCard` shows a planned trip's destination and the distance left, which is the planned route distance less the distance driven; it is hidden without a route preview or a measured distance. `TripControlPanel` shows the live figures with `StopButton`, then "Saving trip…", or "Trip ended, not saved yet" with a retry. A "Back to Home" button after a failed save is not in the design; it keeps a way out, since the screen hides the navigation bar. Trip-only drives have no Pause in the interface; the controller's pause support stays for recovery. An automatic start shows a dismissible banner with its start time. `AccessOffDialog` appears from Home when camera or location access is denied or restricted, and on the trip screen when location is off. Opening Settings from the trip screen keeps the dialog up, and the trip starts once access is allowed.

GPS-only drives reopen in Summary and History with their recorded metrics and map. Video actions require a playable video chunk. GPS-only drives are excluded from media merge selection and video-storage cleanup, and manual deletion removes the session and its linked location data. Physical-device background and screen-lock validation and planned starts remain pending.

A local GRDB harness with simulated location authorization verified denial before trip creation, a GPS-only start, Pause and Resume, final-save retry, correct trace distance, and zero video chunks. It also checked playable video detection against the synthetic MP4 and a missing file.

## Phase 2 M4 — Planned-trip persistence

The database stores one armed plan at a time. Endpoints, labels, and requested mode are encrypted. Starting a planned drive inserts the session and claims its plan in one transaction. Cancellation applies to armed plans, and deleting a claimed drive also deletes its plan. A failed recorder startup can restore the plan for another attempt. Route previews and automatic triggers are pending.

## Phase 2 M4 — Endpoint setup and manual start

Home opens a planner with endpoint search, map pins, and current location. Drivers confirm a start and destination, choose Video or GPS only, then arm the plan. Reopening the planner shows the saved plan with Start now, Edit plan, and Cancel plan. Manual start uses the selected recorder and its existing permission handling. Route preview and region monitoring are still pending.

The planner follows the Phase 2 PlanTrip and PlanPreview designs as two steps inside `PlannedTripView`. `PlanEndpointsView` edits each end as a search field. Typing over a chosen place clears it, so Preview route needs places picked from results, a pin or the current location. Results come from `PlannedEndpointLookup.search` as `PlaceSearchResult` values with a short area line and the straight-line distance from the other end. `PlanPreviewView` requests the route preview when it opens and shows `PlannedRouteMap`, the distance and `durationSeconds` as "about 24 min", Record as, and "Start and stop automatically", which is on by default. With it on, Arm trip opens `PlanArmSheet`. With it off, the button saves the plan without the sheet. Start now arms the plan, then starts it through the same path as Home. The second line of the arm sheet follows the design for video plans. Trip-only plans say the trip also records in the background; the design does not cover that case. `PlannedRoute.durationSeconds` is optional, so routes saved before it existed still decode.

Editing an armed trip creates a draft and leaves its saved plan and automation active. Returning to Home discards the draft. Saving changes replaces the original armed plan in one database transaction, provided the original is still armed.

Current-location and dropped-pin endpoints use Apple reverse geocoding for their display name. The original coordinates remain the routing coordinates. When lookup yields no usable name, the coordinate label keeps the endpoint usable offline. The pin picker centers on the first fresh current-location fix for a new endpoint, unless the driver has already moved the map or chosen a point. Existing endpoints open centered on their saved coordinates.

## Phase 2 M4 — Routing and automatic transitions

The planner requests an optional OSRM preview over HTTPS only after the driver selects Preview route. Configure the Xcode build setting `BLACKBOX_OSRM_BASE_URL` with the approved BlackBox routing endpoint. The checkout leaves the endpoint unset. The client caps response size and duration, blocks redirects, and stores a successful preview with its available graph version in the encrypted plan when armed. Deploying and validating the BlackBox Ghana routing service remains a release task. Its proxy must avoid storing request paths because those paths contain the selected coordinates.

Automatic transitions are opt-in. App launch restores the named Core Location monitor. Region events initiate fresh-fix confirmation. The starting thresholds are a 150 m region, up to 40 m horizontal accuracy, and eight seconds of dwell with no more than five seconds between usable confirmations. Arrival requires leaving the destination area first, at least 30 seconds since start, and a reported speed of at most 4 m/s. Foreground starts use the requested recording mode. Background starts require Always authorization and use GPS only. Manual Stop and manual start remain available. The timing and device-state rules require physical testing before release.

The dependency container retains an active video recording runtime through screen changes. Missing or unavailable Keychain material has a specific launch message, and an unlock event can retry opening drives. Recorded route review adds a local Route only diagram for use without basemap tiles. Planned distance stays distinct from recorded distance.

Local verification covered OSRM response decoding, absence of a route, stale and weak GPS, stopping after an outage, and interruption of dwell by pass-bys. A synthetic ten-hour storage run wrote 18,000 trace fixes and 600 checkpoints. The SQLite file grew by 2,547,712 bytes and had no sidecar at measurement. This run did not measure road accuracy or battery. The simulator opened the planner and selected a start pin. It exposed a picker-state carryover that was fixed by assigning each endpoint picker its own view identity. Physical-device region delivery, locked tracking, protected storage, backup/restore, and road runs remain unverified.

## Phase 2 M5 — Burned-in video location

Video frames now include the speed, timestamp, place label, latitude, and longitude. The capture engine converts each video sample's presentation timestamp from the capture synchronization clock to the host clock before selecting the most recent eligible fix. A fix older than ten seconds, or an unavailable capture clock, produces a GPS-unavailable label. Fresh coordinates remain visible while place lookup is pending or unavailable. The overlay resets at the next trip and clears prior fixes when resuming a paused trip.

The recording flow performs bounded reverse geocoding outside the capture queue. It uses MapKit on supported versions and Core Location on iOS 18. Place labels stay in memory and apply only within 100 metres of their lookup coordinate. Requests run no more than once every 20 seconds. Sharing and export carry the overlay as part of the original frame pixels. If rendering fails, the video still saves and the completed drive reports that some frames lack the overlay.

The Xcode build passed with zero warnings. A local software-renderer probe with an adapted pixel-buffer allocator checked capture-time fix selection, stale GPS, delayed labels, overlay dimensions, and sample timing at 720p, 1080p, and portrait dimensions. The host could not verify the composed pixels. Physical-device footage, Ghana place-name quality, thermal behavior, audio sync, and external playback after trim, merge, or export remain M5 verification work.

## Phase 2 M6 — Map-matching evaluation

Added an offline OSRM Match evidence evaluator and synthetic screening fixture. The example lowers mean absolute distance error from 4.57 m to 2.00 m while introducing one wrong-road regression. It exercises the distinction between a distance improvement and a correct route. The app continues to use the local GPS result pending independently measured field routes and a deployed Ghana graph.

Release verification still requires configured routing, physical iPhone runs for camera and background behavior, the mixed-drive storage and battery run, device upgrade and restore checks, and the TestFlight smoke test.

## Phase 2 M6 — Encrypted trace storage benchmark

New trace batches use a compact versioned binary payload inside the existing authenticated envelope. The payload preserves exact coordinates, timestamps, optional speed, accuracy, and section flags. The reader accepts earlier encrypted JSON batches, including an exact retry that uses the same session and sequence. Earlier builds lack the binary decoder and require rollback compatibility review before opening data written by this build.

The local GRDB harness verified exact round trips, invalid payload rejection, an encrypted JSON batch followed by a binary batch, and reopening both. With 18,000 synthetic fixes and 600 checkpoints, SQLite growth fell from 2,547,712 bytes to 1,388,544 bytes, about 45% less. The measurement covers SQLite on a synthetic workload. Road capture, media bytes, and battery measurements remain part of the physical release run.

## Phase 2 M6 — Automated regressions

The shared BlackBox scheme runs the app-hosted BlackBoxTests Swift Testing suite. It covers legacy encrypted trace payload compatibility at the decoder, binary validation, checkpoint authentication, measured distance across pauses and GPS gaps, arrival dwell, and capture-time HUD fix selection. Run the suite on an iPhone simulator through Product → Test in Xcode.


## Phase 2 — Exported screen design

Home and History follow the Phase 2 P2Home and P2History designs, except that Home keeps its separate Storage card at the user's request. `RouteThumbnail` draws the recorded route and any planned route over a static Apple Maps snapshot for trip-only drives. It draws the route diagram while the basemap loads or when unavailable. `HomeViewModel` loads the last drive's route once per drive for its card. `SessionHistoryViewModel.loadDetails(for:)` loads each row's plan, and for trips its route, as the row appears, and caches them by session. Rows show one note: GPS problems take precedence over "Planned". The share sheet's location notice depends on `videoLocationEnabled`; recordings that predate the setting are treated as showing location.

Home uses the existing Start control with an explicit Video or Trip only selector. It displays an armed plan and exposes the existing Start, Edit, and Cancel commands. An active trip can be reopened directly. The planner uses the shared palette, cards, mode selector, and arm confirmation. History filters by recording mode while preserving selection and deletion, and the share sheet calls out location baked into the video. Home explains the overlay before the first manual video start. Settings groups location access, storage, and route service information.

The tracking screen displays a recent live route and the existing Pause, Resume, and Stop actions. Its map reads at most 240 accepted points in memory, splits the path at recording pauses and GPS gaps, and leaves the complete saved route available in drive review.

The five first-run screens introduce recording modes, permission choices, and the video location preference. Onboarding and Settings share the preference. When disabled for a new recording, route tracking continues and the video renderer draws only time and speed. A completed video stores the preference for its share disclosure. Older recordings and clips of uncertain provenance show a conditional disclosure.

Summary and Drive Detail merge the Phase 1 and Phase 2 layouts through one view, `DriveReviewCards`: the route card, distance driven, Duration / Average / Top speed, Location points and File size tiles (Phase 1's recording details; File size only for video), notices, and the speed chart last. Summary adds a mode chip, a Done pill and the "Drive saved" or "Trip saved" header; Drive Detail hides the navigation bar for a round back button, the drive's time as its title, and its mode, plan and time range below. Video drives end with Play video and Share (plus Merge in History) and Delete; trips end with View route and Delete trip. `RecordedRouteCard` takes an optional `showsRoute` binding so the trip's View route button opens the same route as the card's pill. `RecordedRoutePreview` draws the planned route in the plan colour and the recorded route with a casing, using the shared start and end markers. `DrivenDistanceCard` and `DriveReviewNotices` each have their own file. The card's map and View route open `RouteMapScreen` as a full-screen cover: an Apple map (or the offline `RecordedRouteDiagram` for Route only) under a back button, title, and map key, with Map / Route only, recenter, and a bottom sheet for distance, GPS point stepping and the planned route toggle. GPS gaps between recorded sections are drawn as dotted links. Dragging the selected marker in either view snaps to nearby original GPS fixes. The Apple map defers coordinate conversion until after annotation layout, leaves interaction modes stable, and updates details only when the selected fix changes. It replaces `RecordedRouteMap` and `RecordedRouteFixDetails`. `DisplayFormatting.coordinate(latitude:longitude:)` and `timeWithSeconds(_:)` format GPS points, and the endpoint picker shares the coordinate format.

The shared speed chart supports pinch and button zoom, selection by tapping or dragging, and a full-drive scrub slider. Selection uses the original saved speed checkpoints and retains their time, coordinates, altitude, accuracy and estimated-fix flag. Long traces thin only the plotted line, and the selected checkpoint is retained in the visible series.


The speed chart follows the updated design on top of the interactive `SpeedChartData` model (saved checkpoints, binary-search `nearestIndex`, and `plottedSamples` thinning only very long traces). `SpeedChartCard` owns the selection, zoom level and window centre. Zoom steps through 1×, 2×, 4× and 8×; the design caps it there because one point a minute leaves too few points beyond 8×. `SpeedChartPlot` draws one window with `Canvas`, following the design's scale: gridlines every 25, or 50 when the top speed is over 80. Plotted samples get a dot each; estimated ones are hollow and the top speed's is larger. `SpeedChartPointDetails` shows the chosen point in a fixed 150pt area so the card keeps its height. `PointScrubber` replaces the system `Slider`, which can't be drawn as the design's unfilled track and ringed thumb; it keeps VoiceOver adjustment through `accessibilityAdjustableAction`. Its estimated-point notice uses `SpeedChartData.lastGoodFix(before:)`. Choosing a point outside the window moves the window to it. A drag on the chart chooses points instead of scrolling the page, as in the design. Accuracy and altitude are shown in metres in both speed units.


The burned-in video renderer uses the exported overlay’s bottom-left time and speed plate and bottom-right location plate. It uses the bundled Space Grotesk and Inter faces, cardinal coordinates, and muted unavailable states. The location plate stays hidden when disabled, and a stale fix contributes its age with no coordinates. Both plates are constrained independently so long place names cannot collide with telemetry in portrait.

The capture connection reapplies the drive’s preferred landscape rotation using the actual camera after configuration commits. The video output requests full-size buffers and the writer preserves aspect ratio if a camera supplies a different frame shape. This also covers camera changes during an open chunk.

Both Front-only recording and the front feed in Both mode request 16:9 when the active format supports dynamic aspect ratios. The front output uses AVFoundation’s horizon-level capture angle for the active device rather than inferring it from frame dimensions. Video frames are center-cropped proportionally to the landscape writer canvas before the overlay is drawn. The preview observes its own horizon-level angle for the active lens so it can remain upright independently of the saved video. Dual-camera previews refresh their rotation after the capture session attaches their connections.

The capture screen retains one preview layer across lens changes. It suppresses preview connection updates during capture-session reconfiguration, ignores repeated switch requests while one is outstanding, and reapplies the preview orientation after the output settles.

## Phase 3 M0

The [M0 baseline](phase3-m0-baseline.md) records the Phase 2 compatibility fixture, pause and GPS gap expectations, and seven-point routing smoke check. The fixture tests also cover idempotent trace writes and recovery after a rejected plan claim. The approved Ghana deployment check remains open.

## Phase 3 M1 — Shared media and itinerary persistence

- `VideoChunk` persists an optional camera role and playable duration. The existing single-view queries include pre-Phase 3 chunks. Role-aware queries return selected views and crash recovery explicitly reads all roles.
- `PlaybackTimeline` translates playback and recording time in both directions. The player obtains per-file durations when loading available assets. Metadata-only callers still use the legacy duration correction. At concatenation boundaries, playback enters the next chunk and recording times inside a gap have no seek target.
- `PlannedTrip` stores zero to five ordered stops with stable IDs. Existing two-point payloads decode with an empty stop list. Preview data, stops and endpoints remain inside the existing encrypted record and claim transaction.
- `StorageService.renderTripVideoOutput` reserves a role and an attempt, stages and checks the video, then publishes it under the database write reservation. Startup recognizes a completed rename and marks unfinished attempts interrupted. Trip deletion is shared by History, Summary, Settings and storage cleanup. It records the deletion first, cancels render tasks, removes owned files, then deletes the trip row and its dependent records. Independent clips keep their existing provenance.
- Synthetic tests cover opening the Phase 2 layout after an injected migration rollback, legacy timeline gaps, role-specific durations, ordered stop identity, interrupted output recovery, duplicate reservation and deletion invalidation.
- Xcode built the app and test target for iPhone 17 Simulator. The focused `Phase2UpgradeBaselineTests` suite passed on that simulator. Physical-device validation and a separate checkout-to-checkout database handoff remain pending.

## Phase 3 M2 — Dual-camera recording and review

- Home and the planner offer Dual Camera for supported foreground video configurations. Discovery checks the actual wide-angle front/rear pair and a compatible 720p/24 format. Startup also checks session hardware and system pressure cost. Dual capture uses H.264 and preserves the existing single-camera presets.
- Both cameras share one capture session, microphone and HUD. Their writers rotate and detach together. Each finalized view records its own accepted sample span. A stalled feed is disabled after more than two seconds of surviving footage, measured from the first accepted video frame or the stalled feed’s last accepted frame. Starting the writers and warming up the capture session do not consume this interval. Dual camera samples are routed by their configured video output. Elevated thermal pressure can disable Front while Rear continues. If neither writer produces footage for six seconds, the drive takes the interrupted-save path.
- Stop queues a Combined export from the saved originals. The export composes Rear full-frame and Front inset, labels missing views, and takes audio from one original at a time. It publishes the recorded time spans and source chunk IDs with the output. Automatic cleanup skips drives with active rendering. An interrupted job is retryable from the player.
- Summary and History open a camera selector for rear, front and Combined. The player requests the same trip time across views and displays uncovered intervals. Trim and Share use the selected view. Share indicates cabin footage, detected audio and visible location information.
- Xcode built the app and test target, and the full suite passed on the iPhone 17 simulator running iOS 27.0 with 25 tests and 32 test runs. The packaged synthetic media exported one video track and one audio track across a dual-feed interval and a rear-only interval. Camera-pair admission, live synchronization, system pressure, thermal behavior, and long-drive resource use still require physical-device validation.

## Phase 3 M3 — Trip Only media capture and review

- The active Trip Only screen offers foreground photo and short-video capture. Opening capture requests camera access. Short video defaults to audio on and requests microphone access on Record. AVFoundation enforces the 30-second limit. Capture, preview, and muted or denied audio use the same GPS trip.
- The store reserves the attachment while the trip is active. It stamps the shutter or first video sample against the capture clock and selects the most recent accepted fix within 10 seconds and 25 metres of accuracy. On iOS 18.0–18.1 the movie delegate uses its start callback time. Weak or unavailable fixes leave the item unplaced.
- The capture sheet can end the trip directly. Manual or automatic trip end, app backgrounding and capture interruption stop movie capture. The GPS trip keeps its own end timestamp. A playable output becomes a draft, with Save and Discard available in active-trip review, Summary and History. Startup validates interrupted rows, keeps playable drafts and removes unusable files and rows.
- The shared review lists attachments chronologically and renders map pins grouped by coordinate. Thumbnails load on demand. An unplaced item can be assigned to an original route fix with manual provenance. Sharing exports the individual media file. Attachment placement stays inside BlackBox. Deleting an attachment preserves the route and other media.
- Xcode built the app and test target. The full iPhone 17 simulator suite passed with 27 tests and 34 test runs, including photo save, interrupted movie recovery, encrypted placement, and independent deletion. Live camera permissions, recording, audio, lock behavior and trip-end capture timing still need physical-device verification.

## Phase 3 M4 — Bookmarks, map playback and protected clips

- **Mark moment** saves a stable trip timestamp from live video or the current playback position. Summary, History and the player show chronological bookmarks, and located marks appear on their maps. Removing a mark leaves footage and previously saved clips available.
- The playback map uses the original recorded route. It interpolates only within contiguous trace sections, uses exact fixes for sparse legacy checkpoints and shows when a GPS position is unavailable. Camera changes preserve the requested trip time. A view with a gap offers other roles that cover the moment.
- **Clip moment** opens the trimmer for the selected camera role. The editable default covers available footage within 30 seconds before and 15 seconds after the mark. The trimmer discloses skipped gaps. The new clip is protected by default and opens in the existing clip player and share flow.
- Bookmark exports pin source footage against automatic cleanup and stage an independently playable copy before publication. Explicit source deletion cancels in-progress work. A finished copy retains the original chunk IDs and selected role. Settings shows protected bytes, and the Clips menu can protect, unprotect, or explicitly delete an item.
- The final iPhone 17 simulator suite passed all 31 tests on iOS 27.0. Synthetic cases cover gaps and loop anchors, the default excerpt, duplicate bookmark writes, interrupted publication, and cleanup protection after source deletion. Live-device interaction checks remain pending.

## Phase 3 M5 — Ordered waypoint planning

The planner supports up to five intermediate stops. The existing place picker handles search, map pins, and current location for each stop. Edits retain waypoint identity, reorder changes invalidate pending previews, and reversing the itinerary reverses the stop order. The preview sends the origin, stops, and destination to OSRM in itinerary order. The encrypted plan retains the selected waypoints when routing is unavailable.

Active video and GPS-only trips now use trusted GPS fixes to detect stationary arrival at the next pending stop. Drivers can also check in at an unvisited stop within 1 km of its planned pin. Dwell ends at manual resume or the first reliable fix at least 500 m from the observed check-in coordinate. A reliable fix at 1.5 km also advances the itinerary. Ending a drive closes any open dwell, and Summary and History show visit times and unvisited stops.

Saved trip templates can be created from the planner and opened, edited, renamed, or deleted through its template list. History’s **Use this route again** opens a separate editable draft in the existing planner. The draft retains ordered points and compatible recording preferences, and requests a fresh preview. Arming and starting remain explicit.

Scheduled trips can be created from a confirmed itinerary and edited or cancelled in the planner. Each schedule keeps its chosen time zone, revision, requested mode, and separate actual start time. A fresh fix gates automatic starts. Early starts require a verified entrance, and missed starts distinguish an overlapping trip from waiting for arrival. Background starts require Always location access and fall back to Trip Only. Local reminders and recording notifications use the saved schedule and durable trip transitions.

Hardware verification remains for locked and background wakes, notifications, and stop detection during real drives. The schedule region monitor shares one condition for schedules with the same origin. It registers the earliest 19 distinct eligible origins and reserves a condition for ordinary plan automation. Foreground evaluation considers the full schedule list.

## Phase 3 M6 — GPS-only trip exports

Trip Only Summary and History detail offer PNG and GPX through the existing share confirmation. The PNG uses the same displayed metrics and speed units, shows visited stop durations, and draws recorded sections on a local background. Sparse or missing GPS coverage is shown explicitly. The GPX contains original fixes and UTC timestamps. Pauses and GPS gaps split segments, and legacy checkpoints are exported as isolated points.

The export service generates files after the driver confirms the location disclosure. Outputs stay in the temporary share directory and are removed on completion, cancellation, or failure. The exporter checks that the source trip still exists before returning the file.

## Phase 3 M6 — Incident suggestion pilot

A Debug build launched with `-BlackBoxIncidentPilot` samples device motion at up to 10 Hz during active foreground video. Braking candidates need a fresh, credible speed drop and corroborating horizontal acceleration. Impact candidates need a predominantly horizontal impulse and movement evidence. Mount rotation, stale speed, gaps and closely spaced candidates are filtered. The numerical thresholds are provisional.

Trip Summary and History show suggested moments in the pilot configuration, including time, available location and clip coverage. Keeping a suggestion creates one bookmark with the existing playback and clip flow. Dismissal is durable. A kept bookmark stays visible as a bookmark after the pilot is disabled.

### Field evaluation

Use an instrumented Debug build on representative devices and mounts. Record the build, device and OS, mount position, reviewed video intervals, and whether GPS or footage was unavailable. Include ordinary driving and naturally encountered bumps, stops, and mount changes. Have a reviewer label genuine events from footage before looking at the suggestions. Compare the suggestion times to those labels and record counts for matched events, false positives, missed events, and intervals without enough evidence. Report false positives per reviewed hour, missed events per reviewed event, and usable coverage per reviewed hour.

**Release decision for 2026-12-22**

Keep suggestions disabled for general release. The repository contains synthetic replay and persistence regressions. Field evidence and agreed pass thresholds are pending.

### M6 release evidence

- All 40 tests passed in Release configuration on the iPhone 17 simulator running iOS 27.0 (24A434). The test invocation enabled testability for the existing `@testable` imports. The check used `f57617c` plus the GPX and upgrade-fixture changes below. All 40 tests also passed with Thread Sanitizer enabled in Debug, with no runtime warnings.
- The unsigned Release build for generic iOS passed with the iOS 27.3 SDK. This verifies compilation and linking for iPhone hardware.
- A synthetic file produced by the production GPX encoder passed the [GPX 1.1 schema](https://www.topografix.com/GPX/1/1/) with `xmllint`. GDAL 3.8.5 independently imported six timestamped fixes in three separate segments. The fixture covers the antimeridian, where exported longitudes use −180°.
- The synthetic Phase 2 fixture drops the Phase 3 schedules, templates, visits, and incident tables before reopening. It checks rollback of a deliberately interrupted migration and preservation of sessions, planned routes, clip provenance, and encrypted trace data.
- Device evidence remains open for share-sheet export and cancellation, a Phase 2 app upgrade, dual-camera synchronisation and resource budgets, Trip Only capture and permission changes, stop visits, locked schedules and notification delivery, and on-device deletion and recovery. The approved Ghana routing deployment and TestFlight install and upgrade also remain open. The incident-suggestion pilot remains disabled for general release pending reviewed road data.

### Stop visit and export recovery

Manual check-in stores the tap time and the observed fix separately. Arrival, departure and itinerary resume retain their manual or detected source. Previous visits remain readable with unspecified provenance. Finishing a trip closes open visits in the same database write as the completed session. A failed video save can be retried with the same completed snapshot after writers stop.

On cold launch, an unfinished planned drive with an open visit reopens paused under its original trip ID. The saved stop timer and itinerary are available immediately. The driver explicitly resumes the prior recording mode or saves the drive. The recorder retains existing trace batches and begins the next recorded section with a GPS gap. Saved footage stays associated with the original trip, and its previous camera mode remains selected. An interruption without an open stop visit follows the existing completed-trip recovery.

Startup removes abandoned files from the temporary share directory before allowing a new share. Xcode reported 51 passing test runs on the iPhone 18 Pro simulator (iOS 27.0), including stop recovery in both recording modes, trace continuation without a bridged gap, stop provenance, shared schedule regions, late-arrival and conflict checks, and temporary share cleanup. Physical-device recording and sharing checks, the separate historical-build upgrade, Ghana routing, and TestFlight acceptance remain pending.

## Phase 3 design screens

The Phase 3 page of the design artifact is being implemented screen by screen. Where the design differs from the final PRD, the PRD wins: five intermediate stops, scheduling from any confirmed start with the 10-minute reminder, and a summary picture that still draws the recorded route. Home's camera row adds Front only.

- **Home.** `StartRecordingCard` has a `VideoCameraChoice` row. Rear and Front write the saved default camera through `AppSettings.setDefaultCamera`, which applies at once so the next drive uses it. Front only uses the existing single-camera path with the front camera. Both starts a dual-camera drive and falls back to Rear when `DualCameraDevices.isSupported` is false. The start control is 156pt with a 120pt core. `HomeScheduledTripCard` shows the earliest schedule that hasn't started. A due schedule still marked scheduled or starting reads Checking your location. Waiting for arrival and an active-trip conflict read Missed start, each with its own message. Home reloads schedules every 15 seconds while it is open, and cancelling asks for confirmation.
- **Recording.** `DualCameraRecordingPreview` keeps both role previews alive and swaps their frames, so a swap never reconnects a preview layer. `RecordingHUDCards.swift` holds the stopped-camera card, `RecordingStopCard`, `MarkMomentButton` and the top-centre pills. `ActiveSessionViewModel.lastMarkedAt` drives the "Moment marked" pill and clears with the bookmark message. The video screen no longer uses `TripStopControls`; Trip Only still does.
- **Drive saved.** `DualDriveOutputs` loads per-role lengths and sizes from the chunks and reads the Combined output state. It polls every 2 seconds while Combined is pending, or while no output row exists yet right after Stop. An interrupted output reads as failed, with the space still needed when free space is below both originals. Try again calls `CombinedVideoRenderer.render`. The render reports no percentage, so the card shows an indeterminate bar. An interrupted render is not resumed automatically on reopen, so the note tells the driver to tap Try again. `RecordingDestination` and `HistoryDestination` carry an optional camera role, and `VideoPlayerViewModel` opens on it.
- **History.** `SessionHistoryViewModel.loadDetails` also counts bookmarks, incident suggestions (only while the pilot is on), saved attachments and, for both-cameras drives, the saved original roles plus a ready Combined output. Rows show these as `InfoChip`s in a wrapping layout. "Saved routes" switches to Home through `MainTabView` and sets `PlannedTripViewModel.requestsSavedRoutes`, so the planner opens its templates sheet.
- **Drive detail.** `DriveVideoHero` shows the drive's thumbnail from `ThumbnailStore`, now passed to `SessionDetailViewModel`. The front view has no frame of its own yet, so it shows a cabin placeholder. `TripMomentsCard` replaces `TripIncidentSuggestionList` (removed) and the summary/detail use of `TripBookmarkList`; the player still uses `TripBookmarkList`. Save a clip opens Trim at the moment, on the chosen camera, or on Rear when Combined is showing, because bookmark clips are cut from one camera. Places aren't named because the app has no reverse geocoding.
- **Player.** `VideoPlayerViewModel` adds `momentMarks` (bookmarks and pending suggestions placed with the current `PlaybackTimeline`), `cameraGapFractions` (seams in Rear only or Front only where the other camera has footage), `isAtMarkedMoment`, `isMissingFootageHere` and `play(fromRecordedTime:)`. The "Map & moments" disclosure and `TripBookmarkList` were removed; moments are on the bar and in the Drive detail card. Live stats stay for clips; on drives, the speed and distance so far move into the "Where you were" line. Keep a clip opens the bookmark-clip Trim at the playhead, on Rear when Combined is showing.
- **Play from a place.** `PlayFromPlaceScreen` uses `RecordedRoute.playbackAnchor` for taps on the route, accepted within 30pt of the snapped point. Otherwise a tap within 24pt of the straight link between two recorded sections selects that GPS gap and its times. The player presents it over itself and seeks on Play. `RecordedRouteCard` presents it on video drives in Drive detail, and Play opens the player at that time on the chosen view. Places aren't named because the app has no reverse geocoding.
- **Keep a clip.** `TrimViewModel.role` is now mutable. `selectRole(_:)` reloads the composition around the same moment and keeps the existing trip pin. Before and After are measured from `bookmarkSeconds`. `missingFootageSeconds` compares the recorded span of the chosen stretch with its playback length, so it only counts stretches the camera skipped. Combined bookmark clips were already supported through the output's recorded spans, so they are no longer forced to Rear.
- **Saved clip.** `clipPlayer` destinations carry `justSaved` for the banner. The clip player's `KeptClipCard` toggles `setClipProtection` through `VideoPlayerViewModel.setKept` and refreshes Clips. It names the source drive when the clip came from one drive. The row doesn't navigate, because the drive can live in another tab or be deleted.
- **Clips and storage.** `ClipFilter.kept` filters on `isProtected`. `StorageService.sessionsUsage` walks `sessions/` and `clips/` once each. It counts files under `attachments` folders as Trip captures and `.pending.mp4` files as being made. `StorageBreakdown` derives drive video and unkept clip bytes from those. "Review kept clips" bumps a counter in `MainTabView`, which switches to Clips and sets the filter. "Mark moment while driving" is `AppSettings.markMomentKey` in `@AppStorage`, on by default. "Start with camera" still offers Rear and Front; Both is chosen on Home, because a saved Both default would need its own start rules.
- **Trip Only capture.** `CaptureMomentSheet` checks camera authorization before it hands a kind and the sound choice (`@AppStorage("tripCaptureSound")`) back. `TrackingTripView` opens the camera from the sheet's `onDismiss`, so the sheet and the full-screen cover never overlap. `TripAttachmentCaptureViewModel.retake()` discards the draft and reopens the camera; a draft reopened from the trip screen can't retake (`canRetake`). The review shows no place name and no GPS accuracy, because neither is stored with a capture; it says whether the capture has a placement.
- **Trip media.** `TripAttachmentReview` keeps its name and call sites. It now draws the Captures card and opens `TripMediaViewer` (in `TripMediaViewer.swift`, formerly `TripAttachmentDetail.swift`) or `TripPlaceCaptureScreen` as full-screen covers. `TripAttachmentReviewModel.load()` orders captures by `capturedAt`. `TripCaptureThumbnail` and `TripCapturePin` are shared by the card, viewer and place screen. Placing moves the pin by tapping, because dragging a pin would fight the map's own pan. The pins stay in the Captures card rather than on the summary's route card, which already carries moments and play-from-a-place.
- **Plan stops.** `PlanEndpointsView` draws the start, stops and end in one card; `PlanStopsView` is gone. Stops reorder with `.draggable`/`.dropDestination` on the stop's UUID string and `PlannedTripViewModel.moveStop(id:to:)`, because the planner is a `ScrollView`, not a `List`. `ItineraryMarker` (UI/Components) draws the start, numbered stop and end markers for the planner and later the trip and summary stop lists. The limit stays at `PlannedTrip.maximumStops` (5), not the design's 8. The design's "Can schedule" chip and "Schedule removed" notice are left out, because any confirmed start can be scheduled.
- **Preview, schedule and saved routes.** The schedule sheet explains the rules the evaluator follows, not the design's text. At the time it checks you're near the start; if you aren't, it waits for you to arrive (`waitingForArrival`) rather than marking the trip missed after 15 minutes. The 10-minute reminder is always on, so the design's "Also remind me" switch is left out. The sheet formats dates with `Date.FormatStyle(timeZone:)` in the schedule's own zone. `PlannedTripViewModel.renameTemplate(_:to:)` renames in place. `currentDraft` feeds `SaveRouteSheet`, which replaces the name alert. `PlannedTrip.routeLine` names up to two stops, otherwise counts them. The design's "Or reuse a recent drive" is left out of Saved routes, because History already offers Reuse route on each drive.
- **Stops on the trip screen.** `TripStopControls` is now the HUD itinerary card, shown by `TrackingTripView` instead of `TripDestinationCard` when the plan has stops. `TripStopVisit.skippedAt` (optional, so visits saved earlier still decode) marks a skipped stop. Its `arrival` is the last reliable fix when it was skipped. `isOpen` excludes skipped visits, so recovery and closing open visits leave them alone. `TripStopTracker.skipNextStop()` needs a reliable fix and saves through the same single-write path as arrivals. `distanceToNextStop` drives the card's distance and arrival offer (2 km to offer, 1 km to check in, as before). `TripStopReview` takes the whole plan, plus the trip's start and end.
- **Share a Trip Only drive.** `TripExportMenu` presents `ShareTripSheet` and hands the chosen `ShareConfirmationItem` over once the sheet has gone. `TripExportDetails` (points, parts = recorded sections, first and last fix times) rides on `ShareConfirmationItem.exportDetails`, so the confirmation can describe the GPX without loading the route again. `ShareConfirmationView` draws trip exports separately from videos, clips and captures. `TripSummaryExportImage` is 540 × 675 points at scale 2. It still draws the recorded route locally with `RecordedRouteDiagram`, following the PRD rather than the design's "no locations" card. It counts visited stops (skipped stops are not visited) in place of the old per-stop durations.
- **Trip saved page.** `SessionSummaryViewModel.captures` owns the trip's `TripAttachmentReviewModel`. The summary keeps the chosen capture's ID, so `RecordedRoutePreview` (through `RecordedRouteCard`) and `TripAttachmentReview(model:selectedID:...)` show the same choice; that init hides the card's own map. `DriveReviewCards` splits into `tripCards` and `videoCards`. `capturesCard` puts Captures under the route, and `showsTripExport: false` moves Share trip into the summary's bottom actions. `DriveReviewCards.exportMetrics(...)` builds the export metrics for both places. `saveRoute(named:)` saves the drive's plan as a new `TripTemplate` with a fresh plan ID. `DrivenDistanceCard` is no longer shown for trips, because the Distance tile replaces it.

