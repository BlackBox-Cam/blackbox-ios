# IMPLEMENTATION PLAN

**BlackBox**

iOS Development — Phase 1 Task Breakdown

March 2026  |  5–10 hrs/week  |  Solo Developer

## 1. Overview

This document breaks down every feature in the BlackBox Phase 1 PRD (v1.7) into implementation tasks for the iOS build. Each task is sized to be completable in a single working session (1–4 hours) at a pace of 5–10 hours per week. The tasks are sequenced to build on each other, with dependencies explicitly noted. The Android port (M8) is excluded and will be planned separately.

### 1.1 Architecture

The app follows **MVVM-C** (Model–View–ViewModel with Coordinators) built with SwiftUI and UIKit-backed views where native platform control is required.

- **Views:** SwiftUI for all screens. `UIViewRepresentable` wrappers for `AVCaptureVideoPreviewLayer` (camera preview) and `UIViewControllerRepresentable` for `AVPlayerViewController` (video player). Views bind only to ViewModel state and forward user intents. Async work uses `.task` modifier, not `.onAppear`.

- **ViewModels:** `@MainActor @Observable final class` instances. Each owns screen-specific presentation state modelled with explicit enums (not boolean flags), manages effects via stored `Task` references (cancelled in `deinit`, using `[weak self]`), and communicates with services through protocol-injected dependencies.

- **Coordinators:** `@MainActor @Observable` classes that own `NavigationStack` path arrays (`[Destination]`) and optional sheet state (`Sheet?`). Navigation destinations are `Hashable` enums; sheets are `Identifiable` enums. Views receive navigation closures — they never reference coordinator types directly.
  - `RecordingCoordinator`: Home → ActiveSession → SessionSummary → VideoPlayer
  - `HistoryCoordinator`: SessionHistory → SessionDetail → VideoPlayer
  - `EditingCoordinator`: Clips → VideoPlayer, TrimView, MergeView

- **Services:** Long-lived singleton-style objects created once in `DependencyContainer` and shared. Each service exposes a protocol for testability. Services that publish UI state are `@MainActor @Observable`. The AVFoundation capture engine uses a dedicated GCD queue and is `@unchecked Sendable`.
  - `CameraService` (`@MainActor @Observable`) + `CaptureEngine` (`@unchecked Sendable`)
  - `LocationService` (`@MainActor @Observable`) — delegates marked `nonisolated`, dispatch to `@MainActor`
  - `SpeedService` (`@MainActor @Observable`)
  - `DatabaseManager` (`Sendable`) — all methods `async`, blocking I/O via `Task.detached`
  - `StorageService`, `VideoEditorService`, `ShareService`
  - `ThermalMonitor` (`@MainActor @Observable`) — uses `NotificationCenter.notifications` AsyncSequence

- **Data Layer:** SQLite via GRDB.swift for structured data. File system for video storage. All model structs conform to `Sendable`.

- **Concurrency rules:**
  - `SWIFT_STRICT_CONCURRENCY = complete` enabled from project creation.
  - All UI state on `@MainActor`.
  - AVFoundation pipeline on dedicated serial `DispatchQueue`, wrapped in `@unchecked Sendable` with documented safety invariant.
  - Cross-thread flags use `Mutex` from `Synchronization` framework (iOS 18+).
  - All stored `Task` references use `[weak self]` and are cancelled in `deinit`.
  - `Task.isCancelled` checked in all loops.
  - No `Timer.publish` in views — timers live in ViewModels as `Task`-based loops.

- **Minimum target:** iOS 18. Swift 5.9+. Xcode 16+.

### 1.2 Project Structure

```
BlackBox/
  App/
    BlackBoxApp.swift
    DependencyContainer.swift
  Models/
    Session.swift
    LocationPoint.swift
    VideoChunk.swift
    EditedClip.swift
    Loadable.swift
  Protocols/
    CameraServiceProtocol.swift
    LocationServiceProtocol.swift
    SpeedServiceProtocol.swift
    DatabaseManagerProtocol.swift
    StorageServiceProtocol.swift
    ThermalMonitorProtocol.swift
  Services/
    CaptureEngine.swift
    CameraService.swift
    RecordingEngine.swift
    LocationService.swift
    SpeedService.swift
    DatabaseManager.swift
    StorageService.swift
    VideoCompositionBuilder.swift
    VideoEditorService.swift
    ShareService.swift
    ThermalMonitor.swift
  Features/
    Home/
      HomeView.swift
      HomeViewModel.swift
    Recording/
      ActiveSessionView.swift
      ActiveSessionViewModel.swift
      RecordingCoordinator.swift
      CameraPreviewRepresentable.swift
    SessionSummary/
      SessionSummaryView.swift
      SessionSummaryViewModel.swift
    History/
      SessionHistoryView.swift
      SessionHistoryViewModel.swift
      SessionDetailView.swift
      HistoryCoordinator.swift
    Player/
      VideoPlayerView.swift
      VideoPlayerViewModel.swift
      VideoPlayerRepresentable.swift
      TrimView.swift
      TrimViewModel.swift
      EditingCoordinator.swift
    Clips/
      SavedClipsView.swift
      SavedClipsViewModel.swift
    Settings/
      SettingsView.swift
  UI/
    MainTabView.swift
    Theme.swift
```

### 1.3 Timeline Summary

| **Milestone** | **Focus Area** | **Weeks** | **Hours** | **Key Deliverable** |
| --- | --- | --- | --- | --- |
| M1 | Project setup and architecture | Week 1 | ~8 hrs | Project compiles with all scaffolding |
| M2 | Core recording pipeline | Weeks 2–6 | ~40 hrs | Video records, segments, compresses on iPhone 13 Pro |
| M3 | GPS and speed analytics | Weeks 7–9 | ~24 hrs | Location and speed accurate in test drives |
| M4 | Playback, trimming, merging | Weeks 10–13 | ~30 hrs | Seamless playback; trim and merge correct |
| M5 | Sharing, export, full UI | Weeks 14–16 | ~23 hrs | All 7 screens complete; share sheet functional |
| M6 | Thermal testing and bugs | Weeks 17–18 | ~14 hrs | Thermal throttling validated; critical bugs resolved |
| M7 | TestFlight distribution | Weeks 19–20 | ~10 hrs | Friends testing on iPhone 17 Pro |

## 2. M1 — Project Setup and Architecture (Week 1)

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 1.1 | Create Xcode project | SwiftUI App template. iOS 18 target. Portrait locked. Folder structure per 1.2. Enable `SWIFT_STRICT_CONCURRENCY = complete` in build settings. | 1 | None |
| 1.2 | Add SPM dependencies | GRDB.swift via SPM. Verify project compiles. | 0.5 | 1.1 |
| 1.3 | Define database models | GRDB record structs for Session, LocationPoint, VideoChunk, EditedClip matching PRD Section 6. All structs conform to `Sendable`. Add `Loadable<T>` enum. | 2 | 1.2 |
| 1.4 | Build DatabaseManager | `Sendable` class with `async` methods using `Task.detached` for blocking GRDB I/O. Define `DatabaseManagerProtocol`. | 2 | 1.3 |
| 1.5 | Build DependencyContainer | `@MainActor` class (not `@Observable`) holding all services and factory methods for ViewModels. | 0.5 | 1.4 |
| 1.6 | Define service protocols | Create protocol files: `CameraServiceProtocol`, `LocationServiceProtocol`, `SpeedServiceProtocol`, `StorageServiceProtocol`, `ThermalMonitorProtocol`. | 1 | 1.1 |
| 1.7 | Scaffold coordinators and navigation | `RecordingCoordinator`, `HistoryCoordinator` as `@MainActor @Observable` with path/sheet state. `MainTabView` with `NavigationStack(path:)` per tab using `@Bindable`. Destination enums. Placeholder views. | 2 | 1.5, 1.6 |
| 1.8 | Configure permissions | Info.plist entries: camera, microphone, location (always + when-in-use), photo library. Background modes: audio, location. | 0.5 | 1.1 |
| 1.9 | App entry point | `BlackBoxApp` with `.task`-based initialisation (not `try!`). Error state with `ContentUnavailableView`. | 0.5 | 1.5, 1.7 |

## 3. M2 — Core Recording and Compression Pipeline (Weeks 2–6)

### 3.1 Week 2: Camera Service Foundation

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 2.1 | Create CaptureEngine | `@unchecked Sendable` class. `AVCaptureSession` on dedicated `sessionQueue`. `configure()`, `start(completion:)`, `stop(completion:)` methods. Document safety invariant: all mutable state accessed exclusively on sessionQueue. | 2 | 1.5 |
| 2.2 | Create CameraService | `@MainActor @Observable` class wrapping `CaptureEngine`. Publishes `isRunning` and `currentPosition`. Conforms to `CameraServiceProtocol`. Updates via `Task { @MainActor in }` callbacks from engine. | 1.5 | 2.1, 1.6 |
| 2.3 | Build CameraPreviewRepresentable | `UIViewRepresentable` wrapping `AVCaptureVideoPreviewLayer`. Accepts `AVCaptureSession` from `CaptureEngine`. | 1 | 2.1 |
| 2.4 | Implement camera toggle | `toggleCamera(completion:)` on `CaptureEngine`. CameraService exposes `toggleCamera()` updating `currentPosition` via callback. Store default preference in `UserDefaults`. | 1.5 | 2.2 |
| 2.5 | Build ActiveSessionView | ZStack: camera preview, top HUD, speed display, bottom controls (mute, pause, stop). Double-tap gesture for camera toggle. Inject `ActiveSessionViewModel` via init. Use `.task` for lifecycle work. All `@State` marked `private`. | 2 | 2.3, 2.4 |

### 3.2 Week 3: Video Encoding and Output

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 2.6 | Create RecordingEngine | `@unchecked Sendable` class. `AVAssetWriter` for HEVC in MP4 container. `Mutex<Bool>` for `isRecording` and `isMuted` flags. `startWriting(to:width:height:useHEVC:)`, `appendVideoSample(_:)`, `appendAudioSample(_:)`, `stopWriting() async -> URL?`. | 3 | 2.1 |
| 2.7 | HEVC/H.264 detection | Check hardware support at startup. Store active codec. Fallback to H.264 if needed. | 1 | 2.6 |
| 2.8 | Connect capture delegate to engine | `CaptureEngine` conforms to `AVCaptureVideoDataOutputSampleBufferDelegate` and audio delegate. Reads current engine via `Mutex`. Route video/audio samples to `RecordingEngine`. | 2 | 2.6 |
| 2.9 | Validate output quality | Record 60-second test at 1080p. Verify playback. Check file size ~4 MB/min at HEVC. | 1.5 | 2.8 |

### 3.3 Week 4: Segmentation and Audio

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 2.10 | Five-minute segmentation | `rotateChunk()` on `CaptureEngine` using `Mutex` to atomically swap active `RecordingEngine`. New engine starts before old finishes. Old engine finalised async. | 3 | 2.8 |
| 2.11 | Segment boundary validation | Record across boundary. Verify both chunks playable with no gap. Delegate reads engine via `Mutex` — frames flow to new engine automatically. | 2 | 2.10 |
| 2.12 | Audio capture | `AVCaptureAudioDataOutput` in `CaptureEngine`. Audio samples routed to `RecordingEngine.appendAudioSample()`. Verify synchronised A/V. | 2 | 2.10 |
| 2.13 | Mute/unmute toggle | `RecordingEngine.setMuted(_:)` using `Mutex`. Wire to `ActiveSessionViewModel.toggleMute()`. | 1 | 2.12 |

### 3.4 Week 5: HUD Overlay and Background Recording

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 2.14 | HUD overlay rendering | In video data delegate: CIImage from sample buffer → CoreGraphics text → composited CVPixelBuffer. Timestamp + speed (placeholder "0 km/h"). Monospace font readable at 720p. | 3 | 2.8 |
| 2.15 | Optimise overlay performance | Profile overlay. If >16ms per frame, switch to pre-rendered image updated once per second. Target: ≤2ms per frame. | 2 | 2.14 |
| 2.16 | Audio session for background and calls | `AVAudioSession` with `.playAndRecord`, `.mixWithOthers`. Register for `interruptionNotification`: on call start mute audio, on call end restore. Dispatch state changes to `@MainActor`. | 2 | 2.12 |
| 2.17 | Background recording verification | Record, go to home screen, wait 2 minutes. Confirm no gaps. Test with screen locked. | 1.5 | 2.16 |

### 3.5 Week 6: Storage, Session State Machine, Integration

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 2.18 | Create StorageService | File system layout: `sessions/{id}/chunks/`, `clips/`, `thumbnails/`. Methods: create session directory, calculate total storage, estimate remaining time. Conforms to `StorageServiceProtocol`. | 2 | 1.4 |
| 2.19 | Write chunk metadata to DB | When each chunk finishes: save `VideoChunk` record via `await database.saveVideoChunk()`. | 1 | 2.10, 1.4 |
| 2.20 | Build ActiveSessionViewModel | `@MainActor @Observable final class`. `SessionState` enum: `.idle`, `.recording`, `.paused`, `.completed(Session)`. Protocol-injected services. Task-based elapsed timer with `[weak self]` and `Task.isCancelled`. `deinit` cancels stored tasks. | 2.5 | 2.19 |
| 2.21 | Crash recovery | On launch: check DB for active/paused sessions. Mark as completed with data up to last finalised segment. | 1.5 | 2.20 |
| 2.22 | Wire view to ViewModel | `ActiveSessionView` accepts ViewModel via init. `.task { await viewModel.onAppear() }`. All buttons trigger ViewModel methods. Full flow: start → record → chunks on disk → stop → session saved. | 2 | 2.20, 2.5 |

## 4. M3 — GPS Tracking and Speed Analytics (Weeks 7–9)

### 4.1 Week 7: Location Service

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 3.1 | Create LocationService | `@MainActor @Observable` class. Wraps `CLLocationManager`. `nonisolated` delegate methods dispatch to `@MainActor` via `Task { @MainActor [weak self] in }`. Conforms to `LocationServiceProtocol`. | 1.5 | 1.5, 1.6 |
| 3.2 | Continuous location updates | `startUpdatingLocation()`. Publish `currentLocation`. | 1 | 3.1 |
| 3.3 | Two-minute interval logging | Task-based loop (not `Timer`): `Task { [weak self] in while let self, !Task.isCancelled { self.logCurrentLocation(); try? await Task.sleep(for: .seconds(120)) } }`. Save `LocationPoint` via async DB method. Log once at session start and end. | 1.5 | 3.2, 1.4 |
| 3.4 | Handle GPS signal loss | If `horizontalAccuracy < 0`: save last known position with `isEstimated = true`. | 1.5 | 3.3 |
| 3.5 | Verify background GPS | Record, background app, wait 5 minutes. Confirm location points in DB. | 1 | 3.2, 2.17 |

### 4.2 Week 8: Speed Tracking and Analytics

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 3.6 | Create SpeedService | `@MainActor @Observable`. Converts `CLLocation.speed` (m/s) to km/h or mph. Publishes `currentSpeedFormatted`. Conforms to `SpeedServiceProtocol`. | 1.5 | 3.2, 1.6 |
| 3.7 | Track top speed | Update `topSpeedKmh` on each reading. Persist at 2-minute checkpoint and on session end. | 1 | 3.6, 3.3 |
| 3.8 | Average speed on session end | Query `LocationPoint` records. Exclude `speedKmh < 2`. Compute mean. Write to `Session.averageSpeedKmh`. | 1.5 | 3.7, 2.20 |
| 3.9 | Total distance | Iterate `LocationPoint` records chronologically. Sum `CLLocation.distance(from:)` between consecutive non-estimated points. Write to `Session.totalDistanceMetres`. | 1.5 | 3.3, 2.20 |
| 3.10 | Wire speed to HUD overlay | Pass `SpeedService.currentSpeedFormatted` to HUD renderer. Verify in playback. | 1.5 | 3.6, 2.14 |
| 3.11 | Wire speed to ActiveSessionView | Display `viewModel.currentSpeed` in SwiftUI HUD overlay. | 1 | 3.6, 2.5 |

### 4.3 Week 9: Session Summary and Integration

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 3.12 | Build SessionSummaryView | 2×3 metric grid: duration, distance, avg speed, top speed, location points, file size. Play/Share/Delete buttons. | 2 | 3.8, 3.9 |
| 3.13 | Build SessionSummaryViewModel | `@MainActor @Observable final class`. Loads Session record. Formatted strings. Delete removes session, chunks, points, files. | 1.5 | 3.12, 2.18 |
| 3.14 | Wire RecordingCoordinator flow | On session end: `coordinator.showSummary(sessionId:)`. On dismiss: `coordinator.popToRoot()`. Play/Share buttons wired to empty handlers (M4/M5). | 1.5 | 3.12, 1.7 |
| 3.15 | End-to-end test drive | 15+ minute drive. Verify chunks, location points, speed overlay, session summary. | 2 | 3.14 |

## 5. M4 — Video Playback, Trimming, and Merging (Weeks 10–13)

### 5.1 Week 10: Video Player

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 4.1 | Build VideoPlayerRepresentable | `UIViewControllerRepresentable` wrapping `AVPlayerViewController`. Accept `AVPlayer`. | 2 | 1.5 |
| 4.2 | Build VideoCompositionBuilder | Static `build(from:) async throws -> AVMutableComposition`. Runs off main actor (CPU work). Concatenates chunks into single timeline. | 2.5 | 4.1 |
| 4.3 | Build VideoPlayerView | Full-screen with toolbar: close, trim, share. Session date and duration header. | 1.5 | 4.2 |
| 4.4 | Build VideoPlayerViewModel | `@MainActor @Observable final class`. Accepts `sessionId`, loads chunks, builds composition via `.task`. Uses `Loadable<AVPlayer>` state. | 1.5 | 4.3 |

### 5.2 Week 11: Trim

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 4.5 | Build TrimView | Timeline bar with draggable start/end markers. Duration and estimated file size. Confirm/Cancel. | 2.5 | 4.4 |
| 4.6 | Trim export (remux) | `AVAssetExportSession` with `.passthrough` and `CMTimeRange`. Write to `clips/`. | 2 | 4.5 |
| 4.7 | Trim export (re-encode fallback) | `.presetHighestQuality` for non-keyframe cuts. Progress bar. | 2 | 4.6 |
| 4.8 | Save trimmed clip metadata | Create `EditedClip` record via async DB method. | 1 | 4.6, 1.4 |

### 5.3 Week 12: Merge

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 4.9 | Merge selection UI | Multi-select mode on SavedClips. Merge(N) button. | 2 | 4.8 |
| 4.10 | Merge (remux) | `AVMutableComposition` + `.passthrough` for matching formats. | 2.5 | 4.9 |
| 4.11 | Merge (re-encode fallback) | `.presetHighestQuality` for mismatched formats. Progress. | 1.5 | 4.10 |
| 4.12 | Save merged clip metadata | `EditedClip` with `clipType = .merged`. | 1 | 4.10, 1.4 |

### 5.4 Week 13: Saved Clips

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 4.13 | Build SavedClipsView | Scrollable list. Thumbnail, duration, size, type badge. | 2.5 | 4.8, 4.12 |
| 4.14 | Generate clip thumbnails | `AVAssetImageGenerator`. Cache to `thumbnails/` directory. Run off main actor. | 1.5 | 4.13 |
| 4.15 | Wire clip playback | Tap opens `VideoPlayerView` with single clip. | 1 | 4.13, 4.3 |
| 4.16 | Clip deletion | Swipe-to-delete: remove file, DB record, cached thumbnail. Confirmation alert. | 1 | 4.13 |

## 6. M5 — Sharing, Export, and Full UI (Weeks 14–16)

### 6.1 Week 14: Sharing

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 5.1 | Create ShareService | Presents `UIActivityViewController` via `UIViewControllerRepresentable` helper. | 1.5 | 1.5 |
| 5.2 | File size display before share | Confirmation sheet: file name, duration, size. Warning if >50 MB. | 1.5 | 5.1 |
| 5.3 | Wire share to entry points | Share buttons on SessionSummaryView, VideoPlayerView, SavedClipsView. All invoke ShareService. | 2 | 5.1, 3.12, 4.3, 4.13 |
| 5.4 | Export-to-files | `UIDocumentPickerViewController` in export mode. | 1.5 | 5.1 |

### 6.2 Week 15: Complete UI

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 5.5 | Build HomeView and HomeViewModel | `@MainActor @Observable final class` ViewModel. Start button, last session card, storage bar. Load via `.task { viewModel.onAppear() }`. Uses `Loadable` state. | 2.5 | 1.7, 2.20 |
| 5.6 | Build SessionHistoryView | Scrollable list via `SessionHistoryViewModel` (`@MainActor @Observable`). `Loadable<[Session]>` state. Swipe-delete, multi-select bulk delete. Tap pushes via `HistoryCoordinator`. | 2.5 | 3.12 |
| 5.7 | Build SettingsView | SwiftUI `Form`. `@AppStorage` for all preferences: resolution, speedUnit, defaultCamera, recordAudio, storageCapGB, autoCleanup, appearance. | 2 | 1.7 |
| 5.8 | Auto-cleanup | `StorageService.enforceStorageCap()`. Run via async method after each chunk finalised. Delete oldest session when over cap. | 1.5 | 5.7, 2.18 |

### 6.3 Week 16: Polish

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 5.9 | Dark mode theming | Colour palette in UI/Theme.swift. `.preferredColorScheme(.dark)` default. Light mode toggle in Settings. | 1.5 | 5.5, 5.6, 5.7 |
| 5.10 | Validate touch targets | Audit all buttons. Min 48×48 pt (56×56 on recording screen). | 1 | 2.5, 5.5 |
| 5.11 | Wire all coordinator flows | Verify: Home → Start → Active → Summary → Play → Trim. History → Detail → Play. Clips → Play. Settings apply immediately. | 1.5 | 3.14, 4.15, 5.6 |
| 5.12 | Storage display and warnings | Home screen: storage bar. Warning banner at <500 MB. Auto-pause at <100 MB. | 1.5 | 5.5, 2.18 |

## 7. M6 — Thermal Testing and Bug Fixes (Weeks 17–18)

### 7.1 Week 17: Thermal Management

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 6.1 | Create ThermalMonitor | `@MainActor @Observable`. `for await` over `NotificationCenter.notifications(named: .thermalStateDidChangeNotification)`. `[weak self]` + `guard let self`. Conforms to `ThermalMonitorProtocol`. `deinit` cancels task. | 1 | 1.5, 1.6 |
| 6.2 | Wire throttling to CaptureEngine | When `shouldThrottle`: reconfigure capture format to the Compact fallback (`720p/24fps`) via `CaptureEngine` queue. On recovery, restore the exact pre-throttle format/frame duration if available, otherwise fall back to the prior preset semantics. Log transitions. | 2 | 6.1, 2.6 |
| 6.3 | User alerts | SwiftUI alert when `shouldWarn` during recording, plus dismissible thermal/system-pressure banners on Home, History, and Settings. Recommend end session or reposition phone. | 1 | 6.1, 2.5 |
| 6.4 | Real-world thermal test #1 | Mount iPhone 13 Pro on windshield. 60+ minutes in Accra afternoon sun. Document: thermal transitions, throttling, video quality, battery. | 3 | 6.2, 6.3 |
| 6.5 | Thermal test analysis | Review results. Adjust thresholds if needed. Consider 720p default on degraded battery. | 1 | 6.4 |

### 7.2 Week 18: Bug Fixes and Profiling

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 6.6 | Fix critical bugs | From thermal testing. Priority: recording stops, chunks not saved, DB issues, UI freezes. | 3 | 6.4 |
| 6.7 | Memory profiling | Instruments (Allocations, Leaks) during 30-minute session. Fix leaks. Verify steady-state memory. Check `deinit` logging for retained ViewModels. | 2 | 6.6 |
| 6.8 | Battery profiling | Instruments (Energy Log). Verify ≤15%/hour. Identify hotspots. | 1.5 | 6.7 |
| 6.9 | Thread Sanitiser run | Run 30-minute session with Thread Sanitiser enabled. Fix any data-race warnings. Verify zero warnings. | 1.5 | 6.6 |
| 6.10 | Real-world thermal test #2 | Repeat 60-minute test with fixes. Confirm stability. | 2 | 6.6 |

## 8. M7 — TestFlight Distribution (Weeks 19–20)

### 8.1 Week 19: Release Preparation

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 7.1 | App icon and launch screen | 1024×1024 icon in asset catalog. Launch screen storyboard or Info.plist config. | 2 | None |
| 7.2 | Polish permission descriptions | Review all Info.plist usage strings for clarity and friendliness. | 0.5 | 1.8 |
| 7.3 | Configure App Store Connect | Create app record. TestFlight section. External testers group. | 1 | 7.1 |
| 7.4 | Archive and upload | Archive, distribute to App Store Connect. Wait for processing. | 1.5 | 7.3 |
| 7.5 | Internal smoke test | Full end-to-end via TestFlight: record, summary, playback, trim, merge, share, export, settings, delete. | 2 | 7.4 |

### 8.2 Week 20: Distribution and Feedback

| # | Task | Description | Hrs | Deps |
|---|------|-------------|-----|------|
| 7.6 | Send TestFlight invitations | Add build to external group. Send instructions to friends. | 0.5 | 7.5 |
| 7.7 | Collect and triage feedback | Categorise: critical, major, minor, feature requests. | 2 | 7.6 |
| 7.8 | Fix and push update | Fix critical/major bugs. Archive new build. Notify testers. | 3 | 7.7 |
| 7.9 | Final validation | Confirm fixes. Mark iOS Phase 1 as stable. Begin Android port planning. | 1 | 7.8 |

## 9. Critical Path

Project setup → CaptureEngine → RecordingEngine → Segmentation → HUD → Session state machine → LocationService → SpeedService → Session summary → Video player → Trim → Merge → Clips → Share → Full UI → Thermal → TestFlight

Limited parallel work as solo developer, but some tasks can be interleaved (e.g., SettingsView while waiting for thermal test drive).

## 10. Implementation Risks

| **Risk** | **Likelihood** | **Mitigation** |
| --- | --- | --- |
| HUD overlay drops frames | Medium | Pre-render image once per second (2.15). Fall back to SwiftUI-only overlay. |
| Segment transition drops frames | Medium | `Mutex`-based engine swap. New engine writes before old finishes. |
| Remux trim corrupt at non-keyframe | Low | Detect and fall back to partial re-encode (4.7). |
| iPhone 13 Pro can't sustain 60 min | Medium | Start thermal throttling earlier. Default 720p on degraded battery. |
| Scope underestimated | Low | Defer merge (4.9–4.12) to post-Phase 1 patch if behind. |
| CoreLocation speed inaccurate at low speeds | Medium | Filter <2 km/h. Display "0 km/h" when stationary. |
| Data races between capture pipeline and UI | Medium | `SWIFT_STRICT_CONCURRENCY = complete` from day one. Thread Sanitiser in M6. Two-layer engine/service split. |
