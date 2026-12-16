# PRODUCT REQUIREMENTS DOCUMENT

**BlackBox**

Dashcam Mobile Application — Phase 1

Version 1.7  |  March 2026  |  Draft

| **Document Title** | BlackBox — Dashcam Mobile App PRD (Phase 1) |
| --- | --- |
| **Version** | 1.7 |
| **Date** | March 27, 2026 |
| **Author** | [Your Name] |
| **Type** | Personal Project |
| **Status** | Draft |

## 1. Overview

### 1.1 Purpose

This Product Requirements Document defines the scope, features, and technical specifications for Phase 1 of BlackBox, a personal project to build a mobile dashcam application. BlackBox transforms a smartphone into a fully functional dashcam, enabling drivers to record continuous video footage of their journeys, track location data at regular intervals, and monitor driving speed metrics. The application is intended for personal use by the developer and a small group of friends; it will not be released publicly or monetised.

### 1.2 Product Vision

BlackBox aims to provide a simple, software-only alternative to traditional dashboard cameras for everyday driving. By leveraging the hardware capabilities already present in modern smartphones (camera, GPS, accelerometer), BlackBox eliminates the need for additional equipment while delivering reliable recording, location tracking, and speed analytics for the developer and a small circle of users.

### 1.3 Phase 1 Scope

Phase 1 focuses on delivering a complete recording, review, and sharing experience. The following capabilities are in scope:

- Continuous video recording during an active driving session
- GPS-based location tracking at two-minute intervals
- Real-time speed monitoring with session-level analytics (average and top speed)
- Lossless video compression and local on-device storage
- Session management: start, pause, resume, and end a recording session
- In-app video playback with trimming and clip merging
- Sharing and export via the system share sheet (AirDrop, WhatsApp, save to Photos, etc.)

The following capabilities are explicitly out of scope for Phase 1 and deferred to future phases:

- Cloud backup and synchronisation
- Incident or collision detection
- Multi-camera support — front and rear simultaneous recording (planned for Phase 2)
- Driver behaviour scoring and gamification
- Advanced video editing (annotations, speed adjustment, filters)

## 2. Target Users and Devices

BlackBox is built for personal use. The primary users are the developer and a small group of friends who drive regularly in and around Accra. The app should accommodate varying trip lengths, from short daily commutes to longer inter-city drives. There is no intention to distribute the app publicly, and there are no Ghanaian regulations regarding dashcam recording or GPS tracking that apply to personal use. Distribution will be handled via TestFlight for iOS.

### 2.1 Device Inventory

| **Device** | **Owner** | **Platform** | **HEVC Support** | **Role / Notes** |
| --- | --- | --- | --- | --- |
| **iPhone 13 Pro** | Developer | iOS | Yes (hardware) | Primary dev and test device. Battery health at 68%. |
| **Honor X26** | Developer | Android | Yes (hardware) | Android dev and test device. |
| **iPhone 17 Pro** | Friend group | iOS | Yes (hardware) | End user device. |
| **Samsung S26 Ultra** | Friend group | Android | Yes (hardware) | End user device. |

All four devices support hardware HEVC encoding. The H.264 fallback path will be retained for forward compatibility. The iPhone 13 Pro at 68% battery health serves as a deliberate worst-case stress test device.

## 3. Functional Requirements

### 3.1 Session Management

A session represents a single continuous driving journey. The following rules govern session behaviour:

- The user must be able to start a new recording session with a single tap from the home screen.
- The user must be able to pause and resume a session without losing any previously recorded data.
- When a session is ended, the application must immediately calculate and display the session summary, including total duration, distance covered, average speed, and top speed.
- Sessions must persist across app backgrounding and interruptions. If the user receives a phone call, video recording must continue uninterrupted; only the audio track must be automatically muted for the duration of the call and restored when the call ends. If the OS terminates the app, the session data recorded up to that point must be recoverable.
- Each session must be assigned a unique identifier and timestamp for future retrieval.

### 3.2 Video Recording

- The app must record video using the device's rear-facing camera by default (configurable in settings). During an active session, the user must be able to switch between the front and rear camera without interrupting the recording or losing any frames.
- Audio must be recorded by default alongside video. The user must be able to mute audio at any time during an active session. Muting and unmuting must take effect immediately without interrupting the video recording.
- The user must be able to change zoom during an active session. Available zoom choices must come from the active device’s supported zoom factors rather than hard-coded app presets.
- Recording must continue while the app is in the background or when the device screen is off.
- The supported recording presets are `Compact` (`720p / 24 fps`, default), `Standard` (`720p / 30 fps`), and, where hardware allows, `High` (`1080p / 30 fps`).
- The video feed must include a heads-up display (HUD) overlay showing the current timestamp and the current speed of the vehicle.
- Recorded output is constrained to landscape geometry. If recording begins while the phone is upright, capture defaults to `landscapeLeft` until the user rotates into a supported landscape orientation. Front/rear camera switching must preserve the active landscape recording angle.
- To prevent the loss of an entire session due to a crash or power failure, the recording must be segmented into chunks of no more than five minutes each. Each chunk is a self-contained, playable file.

### 3.3 Location Tracking

- The application must record the device's GPS coordinates every two minutes during an active session.
- Each location data point must include: latitude, longitude, timestamp, altitude (where available), and horizontal accuracy.
- Location data must be stored in a structured format alongside the corresponding session identifier.
- If the GPS signal is temporarily lost, the application must record the last known position and flag the data point as estimated.
- At the end of a session, the collected location data must be usable to render a route map in a future phase.

### 3.4 Speed Tracking and Analytics

- The application must calculate the current speed in real time using GPS velocity data.
- Speed must be displayed in the user's preferred unit: km/h or mph, selectable in settings.
- During an active session, the application must continuously track the highest recorded speed (top speed).
- When a session ends, the application must compute and display the average speed, excluding periods where the vehicle was stationary (speed below 2 km/h).
- Speed data points must be stored at the same two-minute interval as location data.

### 3.5 Video Compression and Storage

- All recorded video must be compressed before being written to permanent local storage.
- The compression must be visually lossless. Recommended: H.265/HEVC at CRF 16–18. H.264/AVC at CRF 18 is an acceptable fallback.
- Compressed video files must be stored in the MP4 container format.
- The application must display total storage consumed and estimated remaining recording time.
- The user must be able to delete individual sessions or bulk-delete sessions older than a specified date.
- An optional automatic cleanup setting must allow a configurable storage cap, including a default `20 GB` option and a `No Cap` option.
- Cleanup policy must be user-selectable: `Off`, `Delete oldest sessions first`, `Delete largest edited clips first`, or `Delete oldest edited clips first`.
- The application must warn the user when managed free space falls below `500 MB` and automatically pause active recording when managed free space falls below `100 MB`.

### 3.6 Video Playback and Editing

- The user must be able to play back any completed session's video directly within the app with scrubbing, play/pause, and full-screen viewing.
- The player must seamlessly stitch five-minute chunks together so the session appears as a single continuous video.
- The user must be able to trim a clip by selecting start and end points. The trimmed clip must be exported as a new standalone MP4 file without re-encoding where possible.
- The user must be able to merge two or more clips into a single MP4 file. Same-format merging must be performed without re-encoding.
- Trimmed and merged clips must be stored separately. Original recordings must never be modified by editing operations.

### 3.7 Sharing and Export

- The user must be able to share any video file via the platform's native share sheet.
- A share button must be accessible from the session summary view, the session detail view, the video player screen, and the clip list. The user should never be more than two taps away from sharing.
- Before sharing, the app must display the file size and warn when the file is large.
- The app must support an export-to-files option.

## 4. Non-Functional Requirements

| **Category** | **Requirement** |
| --- | --- |
| **Performance** | Ready to record within 3 seconds of tapping start. GPS lock within 10 seconds under open-sky conditions. |
| **Battery Efficiency** | Total battery consumption must not exceed 15% per hour of recording on a 4,000 mAh device at 50% screen brightness. |
| **Reliability** | 99.5% uptime during recording sessions. No more than 30 seconds of footage lost on unexpected termination. |
| **Storage Efficiency** | At the `Compact` preset (`720p / 24 fps`) with HEVC encoding, no more than ~250 MB per hour. |
| **Security** | Location data encrypted at rest using AES-256. Session metadata database encrypted. |
| **Compatibility** | iOS 18+ and Android 10 (API 29)+. Graceful fallback to H.264 on devices without HEVC hardware. |
| **Thermal Resilience** | Monitor thermal state and throttle at Serious (iOS) / SEVERE (Android). On iOS, Serious falls back to the Compact preset (`720p / 24 fps`), Critical shows a prominent warning while continuing at reduced quality, and recovery should restore the exact prior device format/frame duration when available. Home, History, and Settings also surface dismissible thermal/system-pressure banners. Android finalises and saves only at EMERGENCY / SHUTDOWN. See Section 7.6. |
| **Editing Performance** | Trim within 5 seconds (no re-encode). Merge within 10 seconds per minute of footage. Progress for operations >3 seconds. |
| **Concurrency Safety** | All shared mutable state protected by actor isolation, `@MainActor`, or `Mutex`. Project compiles with `SWIFT_STRICT_CONCURRENCY = complete`. No data races between capture pipeline, GPS service, and UI. |

## 5. User Interface Overview

### 5.1 Screens

| **Screen** | **Description** |
| --- | --- |
| **Home / Dashboard** | Large start-recording button. Tappable last-session summary card that opens session detail. Total storage used with storage warning state. Navigation to history, clips, settings. |
| **Active Session** | Full-screen camera preview with HUD overlay (speed, elapsed time, recording indicator). Double-tap toggles cameras. Device-backed zoom selector plus mute, pause, and stop buttons. |
| **Session Summary** | Duration, distance, average speed, top speed, location points, file size. Play, share, delete buttons. |
| **Session History** | Scrollable list sorted by date. Swipe-to-delete and bulk delete. Tap opens detail view. |
| **Session Detail** | Session metrics plus play, share, merge, and delete actions. |
| **Video Player** | Full-screen player with scrub bar. Trim and share buttons in toolbar. Merge option. |
| **Saved Clips** | List of trimmed/merged clips with thumbnails. Playback, share, export, delete. |
| **Settings** | Resolution, speed unit, storage cap, cleanup policy, default camera, audio preference, appearance. |

### 5.2 Design Principles

- **Glanceability:** Critical info readable within one second at arm's length.
- **Minimal interaction while driving:** Start, pause, stop each require one tap.
- **Dark mode by default:** Light mode toggle available.
- **Large touch targets:** Minimum 48×48 dp for driving-context buttons.
- **Driving controls:** Recording controls must provide a larger 56×56 touch target.

## 6. Data Model

All model structs must conform to `Sendable` to ensure safe transfer across concurrency boundaries. The application stores structured data locally using SQLite via GRDB.swift on iOS.

### 6.1 Session Entity

| **Field** | **Type** | **Description** |
| --- | --- | --- |
| session_id | UUID | Unique identifier |
| start_time | DateTime | When the session was started |
| end_time | DateTime? | When the session was ended |
| status | Enum | active, paused, or completed |
| total_distance_m | Float | Total distance in metres |
| average_speed_kmh | Float | Average speed (excluding stationary) |
| top_speed_kmh | Float | Highest recorded speed |
| total_file_size_bytes | Int64 | Sum of all chunk sizes |

### 6.2 Location Point Entity

| **Field** | **Type** | **Description** |
| --- | --- | --- |
| point_id | UUID | Unique identifier |
| session_id | UUID (FK) | Parent session |
| latitude | Double | GPS latitude |
| longitude | Double | GPS longitude |
| altitude_m | Float? | Altitude in metres |
| speed_kmh | Float | Speed at recording |
| accuracy_m | Float | Horizontal accuracy |
| timestamp | DateTime | When recorded |
| is_estimated | Bool | True if GPS was unavailable |

### 6.3 Video Chunk Entity

| **Field** | **Type** | **Description** |
| --- | --- | --- |
| chunk_id | UUID | Unique identifier |
| session_id | UUID (FK) | Parent session |
| file_path | String | Relative path to video file |
| start_time | DateTime | Chunk start time |
| end_time | DateTime | Chunk end time |
| file_size_bytes | Int64 | Compressed file size |
| codec | String | hevc or h264 |
| resolution | String | e.g., 1920x1080 |

### 6.4 Edited Clip Entity

| **Field** | **Type** | **Description** |
| --- | --- | --- |
| clip_id | UUID | Unique identifier |
| source_session_ids | JSON Array | Session IDs the clip was derived from |
| source_chunk_ids | JSON Array | Chunk IDs used to produce the clip |
| file_path | String | Relative path to clip file |
| clip_type | Enum | trimmed or merged |
| start_time | DateTime | Clip content start |
| end_time | DateTime | Clip content end |
| duration_seconds | Float | Total duration |
| file_size_bytes | Int64 | Clip file size |
| codec | String | Codec used |
| resolution | String | Resolution |
| created_at | DateTime | When the clip was created |

## 7. Technical Architecture

### 7.1 Platform and Framework

Native development: Swift for iOS, Kotlin for Android. iOS built first on iPhone 13 Pro. Android follows once iOS is stable.

### 7.2 iOS Architecture: MVVM with Coordinators

The iOS app follows **MVVM-C** (Model-View-ViewModel with Coordinators) built with SwiftUI and UIKit-backed views where native platform control is required.

**Architecture layers:**

- **Views:** SwiftUI for all screens. `UIViewRepresentable` for camera preview, `UIViewControllerRepresentable` for video player. Views bind to ViewModel state and forward user intents — they never call services directly. Async work uses `.task` modifier (not `.onAppear`).

- **ViewModels:** `@MainActor @Observable final class` instances that own screen-specific business logic, manage presentation state via explicit state enums (not boolean flags), coordinate effects, and communicate with services via protocol-injected dependencies.

- **Coordinators:** `@MainActor @Observable` classes that own `NavigationStack` path arrays and sheet state. `RecordingCoordinator` manages Home → ActiveSession → Summary → Player. `HistoryCoordinator` manages History → Detail → Player. Navigation destinations are `Hashable` enums; sheets are `Identifiable` enums. Views receive navigation closures — they never reference coordinator types directly.

- **Services:** Long-lived objects created once in `DependencyContainer` and shared. Each service exposes a protocol for testability: `CameraServiceProtocol`, `LocationServiceProtocol`, `SpeedServiceProtocol`, `DatabaseManagerProtocol`, `StorageServiceProtocol`, `VideoEditorServiceProtocol`, `ShareServiceProtocol`, `ThermalMonitorProtocol`.

- **Data Layer:** SQLite via GRDB.swift. All database operations are `async` to avoid blocking the main thread. File system for video storage.

**Concurrency model:**

- All UI-facing state is isolated to `@MainActor` (ViewModels, services that publish to UI, coordinators).
- AVFoundation capture pipeline uses dedicated serial `DispatchQueue` wrapped in `@unchecked Sendable` engine class with documented safety invariant.
- Cross-thread flags (isRecording, isMuted) use `Mutex` from `Synchronization` framework (iOS 18+).
- All stored `Task` references use `[weak self]` and are cancelled in `deinit`.
- Project enables `SWIFT_STRICT_CONCURRENCY = complete` from the start.

**Minimum target:** iOS 18. Swift 5.9+. Xcode 16+.

### 7.3 Video Pipeline

The video pipeline splits into two layers for concurrency safety:

- **CaptureEngine** (`@unchecked Sendable`): Non-`@Observable` class that owns `AVCaptureSession`, camera inputs, data outputs. All AVFoundation operations on a dedicated serial `DispatchQueue`. Never directly accessed by SwiftUI.

- **CameraService** (`@MainActor @Observable`): Thin UI-facing wrapper publishing `isRunning` and `currentPosition`. Delegates to `CaptureEngine`, receives updates via `@MainActor` callbacks.

- **RecordingEngine** (`@unchecked Sendable`): Owns `AVAssetWriter`. Uses `Mutex<Bool>` for `isRecording`/`isMuted` flags. HEVC primary codec; H.264 fallback.

- **Segmentation:** Five-minute MP4 segments. Rotation uses `Mutex` to atomically swap the active engine. Each segment finalised with moov atom.

### 7.4 Location and Speed Service

`LocationService` (`@MainActor @Observable`): Wraps `CLLocationManager`. Delegate callbacks arrive on arbitrary threads and are bridged to `@MainActor` via `Task { @MainActor in }`. Delegates marked `nonisolated`.

`SpeedService` (`@MainActor @Observable`): Converts raw GPS speed to preferred unit. Both services on `@MainActor`, so ViewModel wires them without crossing isolation boundaries.

### 7.5 Background Execution

iOS: audio and location background modes, background task assertion. Android: foreground service with persistent notification. Phone call interruptions: mute audio, continue video, restore on call end.

### 7.6 Thermal Management

`ThermalMonitor` (`@MainActor @Observable`): Observes `ProcessInfo.thermalStateDidChangeNotification` via `NotificationCenter.notifications` AsyncSequence. Task uses `[weak self]` and `guard let self`.

#### 7.6.1 iOS Thermal Thresholds

| **Thermal State** | **App Response** |
| --- | --- |
| **Nominal / Fair** | No action. Record at user-selected quality. |
| **Serious** | Throttle to the Compact fallback (`720p / 24 fps`). Show non-intrusive warning surfaces, including dismissible banners on Home, History, and Settings. |
| **Critical** | Prominent in-session alert recommending session end. Continue at reduced quality. If the device later cools and re-enters a new critical episode, the alert may be shown again. |

#### 7.6.2 Android Thermal Thresholds

| **Thermal Status** | **App Response** |
| --- | --- |
| **NONE / LIGHT / MODERATE** | No action. |
| **SEVERE** | Throttle to 720p and/or 24 fps. Warning. |
| **CRITICAL** | Prominent alert. Continue at minimum quality. |
| **EMERGENCY / SHUTDOWN** | Finalise segment, save all data, stop recording. |

### 7.7 Video Playback and Editing Pipeline

- **Playback:** AVMutableComposition stitches chunks. Composition built off main actor.
- **Trim:** Remux via AVAssetExportSession with `.passthrough`. Re-encode fallback for non-keyframe cuts.
- **Merge:** Remux for matching formats. Re-encode for mismatched. Progress indicator.
- **Non-Destructive:** All edits produce new files. Originals never modified.

### 7.8 Sharing and Export

iOS: UIActivityViewController. Android: Intent.ACTION_SEND. Export via UIDocumentPickerViewController / Storage Access Framework.

## 8. Required Permissions

| **Permission** | **Platform** | **Justification** |
| --- | --- | --- |
| Camera | iOS & Android | Capturing video footage |
| Microphone | iOS & Android | Audio recording (user-toggleable) |
| Location (Always) | iOS & Android | GPS tracking during background recording |
| Photo Library | iOS | Saving exported clips |
| Background Processing | iOS | Maintaining recording when backgrounded |
| Foreground Service | Android | Persistent notification for background recording |
| Storage / Files | Android | Saving video and exported clips |

## 9. Risks and Mitigations

| **Risk** | **Likelihood** | **Impact** | **Mitigation** |
| --- | --- | --- | --- |
| OS kills background recording | Medium | High | Foreground service (Android), background modes (iOS); segmented video. |
| Device overheating | Medium | Medium | Thermal throttling (Section 7.6). On iOS, warn at Critical and continue at reduced quality; finalise and save only at Android emergency/shutdown thresholds. |
| GPS signal loss | High | Low | Record last known position as estimated. Resume on recovery. |
| Storage fills mid-session | Low | High | Warn at 500 MB. Auto-pause at 100 MB. |
| HEVC encoder unavailable | Medium | Low | Detect at startup. Fall back to H.264. |
| Data races between pipeline and UI | Medium | High | Strict concurrency checking. `CaptureEngine` with documented invariant. `Mutex` for cross-queue flags. `@MainActor` for all UI state. |

## 10. Success Metrics

| **Metric** | **Target** | **Measurement** |
| --- | --- | --- |
| Session completion rate | ≥ 90% | Session metadata |
| Average session duration | ≥ 20 minutes | Metadata aggregation |
| Crash-free session rate | ≥ 99.5% | Testing and crash logs |
| Storage efficiency | ≤ 250 MB/hour at 1080p HEVC | Benchmark |
| Compression quality | SSIM ≥ 0.97 | Benchmark |
| Thermal stability | ≥ 60 minutes in direct sunlight | Real-world test drives |
| Data-race freedom | Zero Thread Sanitiser warnings in 60-minute session | Thread Sanitiser in debug builds |

## 11. Phase 1 Milestones

| **Milestone** | **Deliverable** | **Week** | **Exit Criteria** |
| --- | --- | --- | --- |
| M1 | Project setup and architecture | 1 | Xcode project compiles with scaffolding |
| M2 | Core recording pipeline (iOS) | 6 | Video records, segments, compresses on iPhone 13 Pro |
| M3 | GPS and speed analytics (iOS) | 9 | Location and speed accurate in test drives |
| M4 | Playback, trimming, merging (iOS) | 13 | Seamless playback; trim/merge produce correct output |
| M5 | Sharing, export, full UI (iOS) | 16 | Share sheet functional; all 7 screens navigable |
| M6 | Thermal testing and bug fixes (iOS) | 18 | Thermal throttling validated; critical bugs resolved |
| M7 | TestFlight distribution | 20 | Friends confirm stable operation |
| M8 | Android port (Kotlin) | 28 | Feature-complete on Honor X26 |

## 12. Open Questions

- **Android distribution method:** Direct APK, Firebase App Distribution, or Play Store internal track — to be decided during M8.

## 13. Revision History

| **Version** | **Date** | **Changes** |
| --- | --- | --- |
| 1.0 | Mar 20, 2026 | Initial draft. |
| 1.1 | Mar 20, 2026 | Native dev confirmed. Thermal thresholds. Personal use scope. |
| 1.2 | Mar 20, 2026 | iOS first. Device inventory. No regulatory constraints. |
| 1.3 | Mar 20, 2026 | HEVC confirmed all devices. iPhone 13 Pro battery as worst-case baseline. |
| 1.4 | Mar 20, 2026 | Added playback, trimming, merging, sharing. Extended to 28 weeks. |
| 1.5 | Mar 20, 2026 | Added double-tap camera toggle. |
| 1.6 | Mar 21, 2026 | iOS 18+. MVVM-C confirmed. |
| 1.7 | Mar 27, 2026 | Architecture review applied. `@MainActor` ViewModels, protocol DI, `NavigationStack` coordinators. Two-layer video pipeline (`CaptureEngine`/`CameraService`). `@MainActor` LocationService/SpeedService with `nonisolated` delegates. `Mutex` for cross-thread flags. `ThermalMonitor` AsyncSequence. Concurrency safety NFR and data-race success metric. `SWIFT_STRICT_CONCURRENCY = complete`. |
| 1.8 | Apr 9, 2026 | Synced the PRD with the implemented recording presets and current iOS thermal policy: `Compact` is the default preset (`720p / 24 fps`), `Standard` remains `720p / 30 fps`, `High` remains `1080p / 30 fps`, and iOS Critical thermal state now documents warning-plus-reduced-quality behavior instead of forced finalisation. |
