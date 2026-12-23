# BlackBox — Architecture Document

**Version 1.0 — March 2026**

This document describes the complete software architecture of the BlackBox iOS dashcam application. It covers the high-level pattern, every layer and component, data flow, concurrency model, navigation design, data model, file storage layout, and key architectural decisions with their rationale.

---

## 1. Architecture Overview

BlackBox follows **MVVM-C** (Model–View–ViewModel with Coordinators), chosen for its fit with SwiftUI, low ceremony for a solo developer, and clean separation between UI, business logic, and long-lived services.

```
┌─────────────────────────────────────────────────────────────┐
│                        SwiftUI Views                        │
│  HomeView · ActiveSessionView · SessionSummaryView · ...    │
├──────────────┬──────────────────────────┬───────────────────┤
│ Coordinators │       ViewModels         │   UIKit Bridges   │
│ (navigation) │  (screen business logic) │  (camera, player) │
├──────────────┴──────────────────────────┴───────────────────┤
│                      Service Layer                          │
│  CameraService · LocationService · SpeedService · ...       │
├─────────────────────────────────────────────────────────────┤
│                     Engine Layer                            │
│  CaptureEngine · RecordingEngine (AVFoundation, GCD)        │
├─────────────────────────────────────────────────────────────┤
│                      Data Layer                             │
│  DatabaseManager (GRDB/SQLite) · File System (video chunks) │
└─────────────────────────────────────────────────────────────┘
```

### 1.1 Why MVVM-C

| Factor | Value | Implication |
|--------|-------|-------------|
| UI stack | SwiftUI + two UIKit bridges | `@Observable` ViewModels bind cleanly; UIKit bridges are isolated wrappers |
| State complexity | Medium — session state machine, long-running background recording | Explicit state enums in ViewModels handle this well |
| Navigation | 3 distinct flows, mixed presentation (push, sheets, full-screen covers) | Coordinators own navigation state as value types |
| Team | Solo developer | MVVM's minimal ceremony keeps velocity high |
| Effect orchestration | Camera, GPS, audio, thermal — all long-lived | Services outlive screens; ViewModels orchestrate per-screen effects |

Alternatives considered and rejected: TCA (too much boilerplate for scope), Clean Architecture (over-engineered for solo project), VIPER (UIKit-native, poor SwiftUI fit).

---

## 2. Layer Breakdown

### 2.1 Views

All screens are SwiftUI. Views are pure renderers of ViewModel state. They never call services directly.

| Rule | Detail |
|------|--------|
| Async work | `.task` modifier, never `.onAppear` |
| State binding | `@State` for owned ViewModels, `@Bindable` for injected `@Observable` objects needing bindings |
| Navigation | Views receive closures for navigation events — they never reference coordinator types |
| UIKit bridges | `CameraPreviewRepresentable` (`UIViewRepresentable`), `VideoPlayerRepresentable` (`UIViewControllerRepresentable`) |
| View extraction | Complex `body` content extracted into separate `View` structs, never computed properties |

#### Screen Inventory

| Screen | View | ViewModel | Feature Folder |
|--------|------|-----------|----------------|
| Launch (loading, couldn't start) | `LaunchView` (+ `LaunchLogoView`, `LaunchStepRow`) | `AppLauncher` | `UI/Launch/`, `App/` |
| Home / Dashboard | `HomeView` | `HomeViewModel` | `Features/Home/` |
| Active Session (landscape only, via `OrientationLock`) | `ActiveSessionView` (+ `RecordingControlRail`, `SegmentStatusPill`) | `ActiveSessionViewModel` | `Features/Recording/` |
| Session Summary | `SessionSummaryView` | `SessionSummaryViewModel` | `Features/SessionSummary/` |
| Session History | `SessionHistoryView` | `SessionHistoryViewModel` | `Features/History/` |
| Session Detail | `SessionDetailView` | `SessionDetailViewModel` | `Features/History/` |
| Video Player | `VideoPlayerView` | `VideoPlayerViewModel` | `Features/Player/` |
| Trim | `TrimView` | `TrimViewModel` | `Features/Player/` |
| Merge flow (Choose → Review → Trim a part → Merging) | `MergeFlowView`, `MergeSelectView`, `MergeReviewView`, `MergeTrimPartView`, `MergeProgressView` | `MergeFlowViewModel` (+ `MergeReviewPreview`, `MergePartTrimViewModel`) | `Features/Merge/` |
| Saved Clips | `SavedClipsView` | `SavedClipsViewModel` | `Features/Clips/` |
| Settings | `SettingsView` | `SettingsViewModel` + local `@AppStorage` form state | `Features/Settings/` |

### 2.2 ViewModels

Every ViewModel follows the same pattern:

```swift
@MainActor
@Observable
final class SomeViewModel {
    // Published state — private(set) for read-only external access
    private(set) var state: Loadable<SomeData> = .idle

    // Protocol-injected dependencies
    private let database: DatabaseManagerProtocol
    private let someService: SomeServiceProtocol

    // Effect management
    private var loadTask: Task<Void, Never>?

    init(database: DatabaseManagerProtocol, someService: SomeServiceProtocol) {
        self.database = database
        self.someService = someService
    }

    func onAppear() { /* load data */ }

    deinit { loadTask?.cancel() }
}
```

**Invariants enforced on all ViewModels:**

- `@MainActor` — all properties drive SwiftUI views (UI-bound state)
- `@Observable` — SwiftUI observes property changes automatically
- `final class` — no inheritance; composition via protocols
- `private(set)` — Views read state but never mutate it directly
- Explicit state enums (`SessionState`, `Loadable<T>`) — no boolean flag soup
- Stored `Task` references use `[weak self]` — prevents retain cycles
- `deinit` cancels all stored tasks — prevents leaked work
- `Task.isCancelled` checked in all loops — prevents swallowing cancellation

#### State Modelling

```swift
// Session lifecycle
enum SessionState: Equatable {
    case idle
    case recording
    case paused
    case completed(Session)
}

// Async data loading
enum Loadable<Value: Equatable>: Equatable {
    case idle
    case loading
    case loaded(Value)
    case failed(String)
}
```

### 2.3 Coordinators

Coordinators are `@MainActor @Observable` classes that own navigation state as value types. Each tab gets its own coordinator.

```swift
@MainActor
@Observable
final class RecordingCoordinator {
    var path: [RecordingDestination] = []
    var sheet: RecordingSheet?

    func startSession()                       { path.append(.activeSession) }
    func showSummary(sessionId: String)       { path = [.sessionSummary(sessionId: sessionId)] }
    func showPlayer(sessionId: String)        { path.append(.videoPlayer(sessionId: sessionId)) }
    func showTrim(sessionId: String)          { sheet = .trim(sessionId: sessionId) }
    func popToRoot()                          { path.removeAll() }
    func dismissSheet()                       { sheet = nil }
}
```

**Navigation destinations** are `Hashable` enums. **Sheets** are `Identifiable` enums. Views bind to coordinator state via `NavigationStack(path: $coordinator.path)` and `.sheet(item: $coordinator.sheet)`.

| Coordinator | Flow | Presentation |
|-------------|------|-------------|
| `RecordingCoordinator` | Home → ActiveSession → SessionSummary → VideoPlayer | Push stack + sheets for trim/share |
| `HistoryCoordinator` | SessionHistory → SessionDetail → VideoPlayer | Push stack |
| `EditingCoordinator` | SavedClips → VideoPlayer, TrimView, MergeView | Push + sheets |

```
// Destination enums
enum RecordingDestination: Hashable {
    case activeSession
    case sessionSummary(sessionId: String)
    case videoPlayer(sessionId: String)
}

enum RecordingSheet: Identifiable {
    case trim(sessionId: String)
    case shareConfirmation(fileURL: URL, fileSize: Int64)
    var id: String { "\(self)" }
}
```

### 2.4 Service Layer

`DependencyContainer` owns a main-actor `TripController`. The controller claims the current trip and orders durable session writes independently of camera and navigation. The dependency container defers camera graph creation and the codec probe to the video flow. The capture service requests camera permission before configuring video and attaches microphone input only when audio is enabled and authorized. The active recording view model uses it for video. The app-owned GPS-only controller uses the same trip claims and trace capture along with the shared location and speed services. It can continue recording independently of the tracking screen. It also exposes the trip's plan, start reason and start time, so the tracking screen can show the destination, distance left and an automatic-start notice.

Services are long-lived singleton-style objects. They outlive any individual screen. Each service exposes a protocol for testability and is created once in `DependencyContainer`.

| Service | Isolation | Protocol | Responsibility |
|---------|-----------|----------|---------------|
| `CameraService` | `@MainActor @Observable` | `CameraServiceProtocol` | UI-facing wrapper for `CaptureEngine`. Publishes `isRunning`, `currentPosition`, and the current device-backed zoom state. |
| `LocationService` | `@MainActor @Observable` | `LocationServiceProtocol` | Wraps `CLLocationManager`. Publishes `currentLocation`, `authorizationStatus`. |
| `SpeedService` | `@MainActor @Observable` | `SpeedServiceProtocol` | Converts raw GPS speed to km/h or mph. Publishes `currentSpeedFormatted`, `topSpeedKmh`. |
| `ThermalMonitor` | `@MainActor @Observable` | `ThermalMonitorProtocol` | Observes `ProcessInfo.thermalStateDidChangeNotification`. Publishes `thermalState`, `shouldThrottle`, `shouldWarn`, and the shared `ThermalWarningState` episode model used for app-wide thermal/system-pressure banners, including per-episode dismissal and later reappearance for new episodes. |
| `DatabaseManager` | `Sendable` | `DatabaseManagerProtocol` | All methods `async`. Blocking GRDB I/O via `Task.detached`. |
| `StorageService` | `@MainActor` | `StorageServiceProtocol` | File system layout, storage calculation, auto-cleanup. File I/O runs off main actor. |
| `ShareService` | `@MainActor` | — | Resolves share/export URLs, presents `UIActivityViewController` and `UIDocumentPickerViewController` from the active topmost UIKit controller, and cleans temporary merged export files after use. |
| `AppSettings` | `@MainActor @Observable` | — | Mirrors `UserDefaults` into reactive app-wide settings state so services and screens update without relaunch. |

#### Shared Support Objects

| Object | Isolation | Responsibility |
|--------|-----------|---------------|
| `SessionLibraryRefreshController` | `@MainActor @Observable` | Lightweight revision token used to refresh Home and History when sessions are completed or deleted elsewhere in the app. |
| `MediaPathResolver` | `Sendable` | Resolves stale persisted `VideoChunk` and `EditedClip` paths against the current `Documents/BlackBox/...` storage layout plus the legacy `Documents/Recordings/` fallback. |
| `StorageWarningState` | `Sendable` enum | Shared `< 500 MB` warning and `< 100 MB` critical thresholds for Home and active recording. |
| `ThermalWarningPresenting` | `@MainActor` protocol extension | Shares app-wide `ThermalMonitor` banner-state access and dismiss actions across Home, History, and Settings view models. |
| `DisplayFormatting` | Static UI helper | Centralises shared distance and date-range duration formatting used by Home, History, Session Detail, and Session Summary. |
| `TouchTarget` | Static UI helper | Centralises the app-wide `48×48 pt` minimum hit area and `56×56 pt` recording-control minimum. |

### 2.5 Engine Layer

Engines wrap AVFoundation, which requires dedicated GCD queues. They are **not** `@Observable` — SwiftUI never touches them directly. The service layer bridges engine state to `@MainActor` for the UI.

| Engine | Isolation | Responsibility |
|--------|-----------|---------------|
| `CaptureEngine` | `@unchecked Sendable` | Owns `AVCaptureSession`, camera inputs, data outputs. All mutable state on `sessionQueue`. |
| `RecordingEngine` | `@unchecked Sendable` | Owns `AVAssetWriter`. Uses `Mutex<Bool>` for `isRecording`/`isMuted` flags. HEVC primary codec; H.264 fallback. |
| `VideoCompositionBuilder` | Static enum | Builds `AVMutableComposition` from chunk URLs. Runs off main actor (CPU work). |

**CaptureEngine safety invariant:** The session queue owns capture graph mutations and the data-output queue owns writer transitions and per-role sample spans. Mutex-protected values cross those queues. AVFoundation’s blocking session start and stop run on the session queue. The dual-camera graph is scoped to a foreground recording and connects the two wide-angle camera ports, their previews and one microphone. Both feeds use the same session clock.

#### Recording Defaults (M2)

- **Default capture:** Compact 720p / 24fps by default (HEVC primary, H.264 fallback; higher presets remain available).
- **Chunking:** 5-minute chunk rotation by default, with a developer/testing override to use a shorter interval.
- **HUD overlay:** Timestamp + speed must be **burned into the recorded video** (not just displayed as a SwiftUI overlay).
- **Speed in M2:** Placeholder `0` (real speed pipeline is implemented in M3).
- **Foreground requirement:** iOS camera capture is expected to run while the app is in the foreground; prevent auto-lock during active recording and handle capture interruptions gracefully if the app is backgrounded.

The capture engine consumes a timestamped HUD snapshot on its video queue. Place lookup runs outside capture, and the renderer preserves original sample timing when it replaces frame pixels.

### 2.6 Data Layer

Phase 2 adds a [versioned checkpoint cipher and Keychain policy](decisions.md) at the data-layer boundary. Database startup converts legacy checkpoint rows before crash recovery. Planned-trip storage encrypts endpoints and links the plan to its recording in the session-creation transaction. The Home planner uses the recording coordinator to route manual starts through the Video or GPS-only flow. An app-owned monitor restores automatic plans at launch and uses fresh location evidence before requesting a start or an arrival stop. Session rows also store the recording mode, start and stop reasons, and the latest durable active duration and wall-clock boundary. Existing checkpoint callers continue to use `LocationPoint`; GRDB stores the authenticated ciphertext and the IDs needed for lookup and deletion. The video flow also consumes ordered Core Location fixes independently of legacy checkpoints. It stores encrypted trace batches linked to the session and deletes them with the session. New batches use a versioned binary payload. The same reader supports legacy JSON batches under the existing encrypted envelope. An incremental distance accumulator serves live capture, finalization, and recovery. Saved distance coverage distinguishes a measured zero from missing or partial evidence. Summary and History share a route view model. It decrypts saved traces through the database service and prepares simplified MapKit geometry off the main actor while preserving the original fixes for inspection.

Phase 3 adds camera roles and measured playback duration to chunk metadata. Legacy rows resolve to the single-camera role. A role-specific `PlaybackTimeline` maps between decoded playback offsets and the trip recording clock. A missing role interval or paused span cannot produce a seek target. Planned stops use stable IDs and live in the existing encrypted plan payload. The optional dual-camera plan preference applies to foreground video. A locked planned start still uses the GPS-only path.

`StorageService` owns trip deletion and video output work. The output catalog holds one row per trip and camera role with a unique staging attempt. The database serializes output publication against durable deletion intent. Startup reconciles interrupted output and resumes pending deletions before regular recording recovery. See [the Phase 3 media decision](decisions.md).

Trip Only attachments use a short-lived capture graph owned by the foreground capture screen. The app-owned GPS controller finishes independently. The attachment store owns one file and one encrypted placement record per capture. It reconciles recoverable drafts at launch before review loads them. Summary and History share the same media review model.

Manual bookmarks belong to their trip clock and store optional location with the existing authenticated location envelope. Playback uses original fix identity and contiguous trace sections for map seeks. Bookmark clips hold a source reservation during selection and export. A staged file and durable publication record let recovery finish an independent clip after an interrupted rename. See [the protected clip decision](decisions.md).

| Component | Technology | Responsibility |
|-----------|-----------|---------------|
| `DatabaseManager` | GRDB.swift (SQLite) | Structured data: sessions, location points, video chunks, edited clips |
| File system | iOS Documents directory | Video chunk files, edited clip files, cached thumbnails |

---

## 3. Dependency Injection

`DependencyContainer` is a `@MainActor` class (not `@Observable`) that creates all services once and provides factory methods for ViewModels.

```swift
@MainActor
final class DependencyContainer {
    let database: DatabaseManager
    let cameraService: CameraService
    let locationService: LocationService
    let speedService: SpeedService
    let thermalMonitor: ThermalMonitor
    let storageService: StorageService
    let shareService: ShareService
    let appSettings: AppSettings
    let sessionLibraryRefreshController: SessionLibraryRefreshController

    init() throws {
        self.database = try DatabaseManager()
        self.cameraService = CameraService()
        self.locationService = LocationService()
        self.speedService = SpeedService()
        self.thermalMonitor = ThermalMonitor()
        self.appSettings = AppSettings()
        self.storageService = StorageService(database: database)
        self.shareService = ShareService()
        self.sessionLibraryRefreshController = SessionLibraryRefreshController()
    }

    // Factory methods produce ViewModels with injected protocols
    func makeActiveSessionViewModel() -> ActiveSessionViewModel {
        ActiveSessionViewModel(
            cameraService: cameraService,
            locationService: locationService,
            speedService: speedService,
            database: database
        )
    }

    func makeSessionSummaryViewModel(sessionId: String) -> SessionSummaryViewModel {
        SessionSummaryViewModel(sessionId: sessionId, database: database)
    }

    func makeSessionHistoryViewModel() -> SessionHistoryViewModel {
        SessionHistoryViewModel(database: database)
    }

    func makeSessionDetailViewModel(sessionId: String) -> SessionDetailViewModel {
        SessionDetailViewModel(sessionId: sessionId, database: database)
    }

    func makeVideoPlayerViewModel(sessionId: String) -> VideoPlayerViewModel {
        VideoPlayerViewModel(sessionId: sessionId, database: database)
    }

    func makeTrimViewModel(sessionId: String) -> TrimViewModel {
        TrimViewModel(sessionId: sessionId, database: database)
    }

    func makeSavedClipsViewModel() -> SavedClipsViewModel {
        SavedClipsViewModel(database: database)
    }

    func makeHomeViewModel() -> HomeViewModel {
        HomeViewModel(database: database)
    }
}
```

**Design decisions:**
- Not `@Observable` because it holds services — it does not publish state changes.
- `@MainActor` because it is created and accessed from the UI layer.
- Factory methods inject protocols, not concrete types, for testability.
- Created once at launch by `AppLauncher` (driven from `BlackBoxApp`'s `.task`), which opens the database, runs crash recovery and checks storage first, then builds the container with `DependencyContainer(database:)`. Errors show the "BlackBox couldn't start" screen with Try again (never `try!`).
- The container also owns cross-flow reactive helpers such as `AppSettings`, `SessionLibraryRefreshController`, and the shared `ShareService`.

---

## 4. Concurrency Architecture

The project compiles with `SWIFT_STRICT_CONCURRENCY = complete` from day one, targeting zero data races.

### 4.1 Isolation Boundaries

```
@MainActor                              Background Queues
┌────────────────────────────┐    ┌──────────────────────────────┐
│ Views                      │    │ CaptureEngine (sessionQueue)  │
│ ViewModels                 │    │ RecordingEngine (writerQueue)  │
│ Coordinators               │    │ DatabaseManager (Task.detached)│
│ CameraService              │◄──►│ VideoCompositionBuilder       │
│ LocationService             │    │ StorageService (file I/O)     │
│ SpeedService               │    │ Thumbnail generation          │
│ ThermalMonitor             │    └──────────────────────────────┘
│ DependencyContainer        │
└────────────────────────────┘
         ▲
         │ Mutex<Bool> for cross-boundary flags
         │ (isRecording, isMuted, hudSpeedText)
```

### 4.2 How Each Boundary Is Crossed

| Crossing | Mechanism | Example |
|----------|-----------|---------|
| Engine → Service | `Task { @MainActor in }` callback | `CaptureEngine` notifies `CameraService` that recording started |
| System delegate → Service | `nonisolated` delegate + `Task { @MainActor [weak self] in }` | `CLLocationManagerDelegate.didUpdateLocations` bridges to `LocationService.currentLocation` |
| ViewModel → Database | `async` method (internally `Task.detached`) | `viewModel.stopSession()` calls `await database.saveSession()` |
| ViewModel → Engine | Dispatch to engine's GCD queue | `cameraService.captureEngine.applyThermalThrottle()` dispatches to `sessionQueue` |
| Engine ↔ Engine | `Mutex` for shared flags | `RecordingEngine.isRecording` read by `CaptureEngine`'s sample buffer callback |
| ViewModel → HUD renderer | `Mutex<String>` | `hudSpeedText` written on `@MainActor`, read on `dataOutputQueue` |

### 4.3 Task Lifecycle Rules

Every stored `Task` in the project follows these rules without exception:

1. **`[weak self]` in closure** — prevents retain cycles since the owner stores the task reference.
2. **`Task.isCancelled` checked in loops** — cooperative cancellation; prevents zombie work.
3. **Cancelled in `deinit`** — ensures work stops when the owner is deallocated.
4. **No `Timer.publish`** — all timers are `Task`-based loops with `Task.sleep(for:)`.

```swift
// Canonical pattern for a long-running task
private var timerTask: Task<Void, Never>?

func startTimer() {
    timerTask?.cancel()
    timerTask = Task { [weak self] in
        while let self, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { break }
            self.elapsedSeconds += 1
        }
    }
}

deinit { timerTask?.cancel() }
```

### 4.4 Concurrency Tools

| Tool | When Used |
|------|-----------|
| `@MainActor` | All UI-bound state (ViewModels, UI-facing services, coordinators) |
| `@unchecked Sendable` | AVFoundation wrappers with documented GCD queue invariant |
| `Mutex` (from `Synchronization`) | Cross-thread flags (`isRecording`, `isMuted`, `hudSpeedText`) |
| `Task.detached` | Running blocking GRDB I/O off `@MainActor`; capturing only `Sendable` values |
| `nonisolated` | System delegate callbacks that arrive on arbitrary threads |
| `async/await` | All database methods, composition building, export operations |

---

## 5. Data Flow

### 5.1 View ↔ ViewModel ↔ Service

```
View                    ViewModel                   Service
  │                         │                          │
  │── .task ───────────────▶│                          │
  │                         │── await onAppear() ─────▶│
  │                         │◀── @Observable state ────│
  │◀── @Observable state ──│                          │
  │                         │                          │
  │── button tap ──────────▶│                          │
  │                         │── startRecording() ─────▶│
  │                         │◀── isRunning = true ─────│
  │◀── UI updates ─────────│                          │
```

### 5.2 Recording Data Flow

This is the most complex flow in the app, spanning all layers:

```
User taps Start
    │
    ▼
ActiveSessionViewModel.startSession()
    │
    ├── CameraService.start()
    │       └── CaptureEngine.start() [on sessionQueue]
    │               └── AVCaptureSession.startRunning()
    │
    ├── LocationService.startUpdating()
    │       └── CLLocationManager.startUpdatingLocation()
    │
    ├── Start elapsed timer (Task-based loop)
    │
    └── Start location logging (Task-based loop, every 2 minutes)
            └── database.saveLocationPoint() [async, off main actor]

Every 5 minutes (segment rotation):
    RecordingEngine #1 ── finishWriting() ──▶ save VideoChunk to DB
    RecordingEngine #2 ── startWriting()     (atomic swap via Mutex)

Each video frame:
    CaptureEngine.dataOutputQueue
        └── RecordingEngine.appendSampleBuffer()
                └── AVAssetWriter.write() [HEVC or H.264]
                └── HUD overlay renderer reads hudSpeedText via Mutex

User taps Stop
    │
    ▼
ActiveSessionViewModel.stopSession()
    ├── Cancel timer and location logging tasks
    ├── CameraService.stop()
    ├── Log final location point
    ├── Calculate average speed (from DB, excluding < 2 km/h)
    ├── Calculate total distance (from consecutive GPS points)
    ├── Update Session record in DB
    └── Navigate to SessionSummary via coordinator
```

### 5.3 Thermal Data Flow

```
iOS thermal notification
    │
    ▼
ThermalMonitor (for await NotificationCenter.notifications)
    │ Updates thermalState, shouldThrottle, shouldWarn
    ▼
ActiveSessionViewModel observes thermalMonitor
    │
    ├── shouldThrottle == true
    │       └── CaptureEngine.applyThermalThrottle(enable: true)
    │               └── [on sessionQueue] switch to Compact fallback
    │                   (720p/24fps)
    │
    ├── shouldWarn == true
    │       └── Show SwiftUI alert recommending session end
    │
    └── shouldThrottle == false (recovery)
            └── CaptureEngine.applyThermalThrottle(enable: false)
                    └── [on sessionQueue] restore the exact prior
                        device format / frame duration when available,
                        else fall back to the prior preset semantics

App-wide surfaces observe thermalMonitor
    │
    ├── HomeView
    ├── SessionHistoryView / SessionDetailView
    └── SettingsView
            └── Show dismissible warning banners while the device
                remains in an elevated thermal / system-pressure state
```

### 5.4 Playback and Editing Data Flow

```
User opens VideoPlayerView
    │
    ▼
VideoPlayerViewModel.onAppear() [via .task]
    ├── Fetch VideoChunk records from DB
    ├── VideoCompositionBuilder.build(from: chunkURLs) [off main actor]
    │       └── AVMutableComposition concatenates chunk timelines
    ├── Create AVPlayer with composition
    └── playerState = .loaded(player)

User taps Trim
    │
    ▼
TrimViewModel
    ├── User adjusts start/end markers
    ├── exportTrimmedClip()
    │       ├── Try AVAssetExportSession with .passthrough (fast, no quality loss)
    │       ├── If passthrough fails → fallback to .presetHighestQuality (re-encode)
    │       ├── Progress polling via Task loop (200ms interval)
    │       └── Save EditedClip record to DB
    └── Navigate back

User taps Merge (Clips header, drive detail or player; full-screen cover)
    │
    ▼
MergeFlowViewModel
    ├── Choose: drives + clips (All / Drives / Clips), tapped in order; a drive opened from
    │   its detail or player starts as part 1
    ├── goToReview(): MergeMediaResolver measures each source's files → [MergePart]
    ├── Review: MergeReviewPreview plays the joined parts; reorder (drag handle / VoiceOver
    │   actions), remove, or trim a part (MergePartTrimViewModel sheet; source unchanged)
    ├── startMerge()
    │       ├── MergeCompositionBuilder joins every part's kept segments into one composition
    │       ├── VideoEditorService.exportComposition: .passthrough when all parts share a
    │       │   format (fallback to .presetHighestQuality), else .presetHighestQuality
    │       ├── Cancel → back to Review, partial file removed
    │       └── Save merged EditedClip to DB, invalidate the clips library
    └── Host closes the cover and pushes the new clip's player with MergedClipSummary
```

---

## 6. Data Model

All model structs are value types conforming to `Codable`, `Identifiable`, `Sendable`, `FetchableRecord`, and `PersistableRecord` (GRDB).

### 6.1 Entity Relationship

```
Session (1) ──────┬──── (*) LocationPoint
                  │
                  └──── (*) VideoChunk

EditedClip ──── references Session IDs and Chunk IDs via JSON arrays
```

### 6.2 Session

| Field | Type | Description |
|-------|------|-------------|
| `id` | `String` (UUID) | Primary key |
| `startTime` | `Date` | When recording started |
| `endTime` | `Date?` | When recording ended |
| `status` | `String` | `"active"`, `"paused"`, or `"completed"` |
| `totalDistanceMetres` | `Double` | Sum of GPS point-to-point distances |
| `averageSpeedKmh` | `Double` | Mean speed excluding stationary (< 2 km/h) |
| `topSpeedKmh` | `Double` | Highest recorded speed |
| `totalFileSizeBytes` | `Int64` | Sum of all chunk file sizes |

### 6.3 LocationPoint

| Field | Type | Description |
|-------|------|-------------|
| `id` | `String` (UUID) | Primary key |
| `sessionId` | `String` (FK) | Parent session |
| `latitude` | `Double` | GPS latitude |
| `longitude` | `Double` | GPS longitude |
| `altitudeMetres` | `Double?` | Altitude |
| `speedKmh` | `Double` | Speed at recording (converted from m/s) |
| `accuracyMetres` | `Double` | Horizontal accuracy |
| `timestamp` | `Date` | When recorded |
| `isEstimated` | `Bool` | True if GPS was unavailable (`horizontalAccuracy < 0`) |

### 6.4 VideoChunk

| Field | Type | Description |
|-------|------|-------------|
| `id` | `String` (UUID) | Primary key |
| `sessionId` | `String` (FK) | Parent session |
| `filePath` | `String` | Relative path to MP4 file |
| `startTime` | `Date` | Chunk start time |
| `endTime` | `Date` | Chunk end time |
| `fileSizeBytes` | `Int64` | Compressed file size |
| `codec` | `String` | `"hevc"` or `"h264"` |
| `resolution` | `String` | e.g., `"1920x1080"` |

### 6.5 EditedClip

| Field | Type | Description |
|-------|------|-------------|
| `id` | `String` (UUID) | Primary key |
| `sourceSessionIds` | `String` (JSON) | Session IDs the clip derives from |
| `sourceChunkIds` | `String` (JSON) | Chunk IDs used |
| `filePath` | `String` | Absolute path to clip file |
| `clipType` | `String` | `"trimmed"` or `"merged"` |
| `mergeParts` | `String?` | Merged clips: JSON `MergedClipSummary` (part titles, lengths, trimmed flags); `nil` otherwise |
| `startTime` | `Date` | Absolute source-media timestamp where the edited output begins |
| `endTime` | `Date` | Absolute source-media timestamp where the edited output ends |
| `durationSeconds` | `Double` | Actual playable duration of the edited output |
| `fileSizeBytes` | `Int64` | File size |
| `codec` | `String` | Codec used |
| `resolution` | `String` | Resolution |
| `createdAt` | `Date` | When the clip was created |

M4 rule: `EditedClip.startTime` / `endTime` are provenance fields, not clip-local offsets. `durationSeconds` is the authoritative playback length. `EditedClip.filePath` remains absolute. See `files/BlackBox_M4_Metadata_Contract.md` for the full M4 trim/merge contract, including flattened `sourceSessionIds` / `sourceChunkIds`, raw-session merge entry points, trimmed-range merge support, and highest-quality re-encode expectations.

---

## 7. File Storage Layout

Trip media lives under the app’s Documents directory:

```
Documents/
  BlackBox/
    sessions/
      {session-id}/
        chunks/
          {chunk-id}.mp4        ← 5-minute HEVC segments
          {chunk-id}.mp4
        attachments/
          {attachment-id}.jpg  ← Trip Only photo
          {attachment-id}.mov  ← Trip Only short video
    clips/
      {clip-id}.mp4             ← trimmed or merged clips
    thumbnails/
      {clip-id}.jpg             ← cached clip thumbnails
```

**Storage management:**
- Home screen displays total storage consumed and estimated remaining recording time.
- Users configure a storage cap (5 GB, 10 GB, 20 GB) in Settings.
- `StorageService.enforceStorageCap()` runs after each chunk is finalised, deleting the oldest session when over cap.
- Warning banner at < 500 MB free. Auto-pause recording at < 100 MB.
- Deletion cascades: removing a session deletes its chunk files, location points, and database records.

**Non-destructive editing:** All trim and merge operations produce new files in `clips/`. Original session recordings are never modified.

---

## 8. Navigation Architecture

### 8.1 Tab Structure

```swift
TabView {
    Tab("Home", systemImage: "house.fill")     → HomeTab (RecordingCoordinator)
    Tab("History", systemImage: "clock.fill")   → HistoryTab (HistoryCoordinator)
    Tab("Clips", systemImage: "film.stack.fill") → ClipsTab (EditingCoordinator)
    Tab("Settings", systemImage: "gearshape.fill") → SettingsView
}
```

Each tab owns its own `NavigationStack` with a coordinator-managed path. Dark mode is the default; a light mode toggle is available in Settings.

### 8.2 Navigation Flows

```
Recording Flow (RecordingCoordinator):
  Home ──[Start]──▶ ActiveSession ──[Stop]──▶ SessionSummary ──[Play]──▶ VideoPlayer
                                                    │
                                                    ├──[Trim]──▶ TrimView (sheet)
                                                    └──[Share]──▶ ShareConfirmation (sheet)

History Flow (HistoryCoordinator):
  SessionHistory ──[Tap]──▶ SessionDetail ──[Play]──▶ VideoPlayer

Editing Flow (EditingCoordinator):
  SavedClips ──[Tap]──▶ VideoPlayer
             ──[Merge]──▶ MergeView
```

### 8.3 Design Principles

- Views receive navigation closures — they never reference coordinator types directly.
- Navigation destinations are `Hashable` enums, sheets are `Identifiable` enums.
- Coordinators are `@MainActor @Observable` so SwiftUI can bind to their path/sheet state.
- `$coordinator.path` provides bindings directly since coordinators are owned via `@State`.

---

## 9. Video Pipeline Architecture

The video pipeline is the most architecturally significant subsystem. It uses a two-layer design to satisfy both AVFoundation's threading requirements and Swift's concurrency model.

### 9.1 Two-Layer Design

```
@MainActor                           GCD Serial Queue
┌─────────────────────┐        ┌──────────────────────────┐
│    CameraService    │        │     CaptureEngine        │
│  (@Observable)      │───────▶│  (@unchecked Sendable)   │
│                     │        │                          │
│  isRunning          │◀───────│  AVCaptureSession        │
│  currentPosition    │  Task  │  sessionQueue             │
│                     │@MainActor│  dataOutputQueue         │
└─────────────────────┘        └──────────┬───────────────┘
                                          │
                                          │ sample buffers
                                          ▼
                               ┌──────────────────────────┐
                               │    RecordingEngine       │
                               │  (@unchecked Sendable)   │
                               │                          │
                               │  AVAssetWriter           │
                               │  Mutex<Bool> isRecording │
                               │  Mutex<Bool> isMuted     │
                               └──────────────────────────┘
```

**Why GCD, not actors:** `AVCaptureSession.startRunning()` blocks the calling thread. Blocking on an actor's cooperative executor is illegal — it would deadlock the cooperative thread pool. The serial GCD queue must stay.

**Why `@unchecked Sendable`:** The compiler cannot verify that all mutable state is accessed exclusively on `sessionQueue`. The developer documents this invariant as a comment. Any violation will be caught by Thread Sanitiser.

### 9.2 Segment Rotation

Sessions are divided into 5-minute MP4 segments for crash resilience (at most 5 minutes of footage lost on unexpected termination). Rotation uses `Mutex` to atomically swap the active `RecordingEngine`:

```
Time: 0:00                    5:00                    10:00
       │── RecordingEngine A ──│── RecordingEngine B ──│── RecordingEngine A ──▶
                               ▲
                               │ Mutex-protected atomic swap
                               │ Engine A finalises, Engine B starts
```

Each segment is finalised with its moov atom written, making it immediately playable even if the app crashes before the next segment starts.

### 9.3 Codec Selection

- **Primary codec:** HEVC (H.265) — used across all recording presets for better compression, with the `Compact` preset (`720p/24fps`) targeting roughly ~250 MB/hour
- **Fallback:** H.264 — detected at startup if HEVC hardware encoder is unavailable
- **Thermal throttle:** switch to the `Compact` fallback (`720p/24fps`) when thermal state reaches `.serious`, then restore the exact pre-throttle device format and frame duration if available, or the prior preset semantics otherwise

### 9.4 HUD Overlay

The HUD renderer burns timestamp, speed, and recording indicator into each video frame on the `dataOutputQueue`. Speed text crosses the `@MainActor` → `dataOutputQueue` boundary via `Mutex<String>`, written by the ViewModel after each `SpeedService` update and read by the renderer on each frame.

---

## 10. Background Execution

BlackBox continues recording when the app is backgrounded or the screen is locked.

| Mechanism | Purpose |
|-----------|---------|
| Audio background mode | Keeps the app alive via `AVAudioSession` with `.playAndRecord` |
| Location background mode | Enables continuous GPS updates |
| Background task assertion | Additional protection against suspension |

**Phone call handling:** On interruption notification, mute audio (continue video). On call end, restore audio. State changes dispatched to `@MainActor`.

**Crash recovery:** On launch, check the database for sessions with `status = "active"` or `"paused"`. Mark them as `"completed"` with data up to the last finalised segment.

---

## 11. Permissions

| Permission | Usage Description | Background Mode |
|------------|------------------|----------------|
| Camera | "BlackBox needs the camera to record video of your journeys." | — |
| Microphone | "BlackBox records audio with your video. You can mute it anytime." | — |
| Location (Always + When In Use) | "BlackBox tracks your location to measure speed and distance while recording." | Location updates |
| Photo Library (Additions) | "BlackBox saves video clips to your photo library when you export." | — |
| — | — | Audio, AirPlay, and Picture in Picture |

---

## 12. Project Structure

```
BlackBox/
  App/
    BlackBoxApp.swift                  ← Entry point: LaunchView until AppLauncher is ready
    AppLauncher.swift                  ← Startup steps, minimum logo time, failure state
    AppDelegate.swift                  ← Supported orientations, from OrientationLock
    OrientationLock.swift              ← Locks the recording screen to landscape
    DependencyContainer.swift          ← Service creation, ViewModel factories
  Models/
    Session.swift                      ← GRDB record
    LocationPoint.swift                ← GRDB record
    VideoChunk.swift                   ← GRDB record
    EditedClip.swift                   ← GRDB record
    Loadable.swift                     ← Generic async state enum
  Protocols/
    CameraServiceProtocol.swift
    LocationServiceProtocol.swift
    SpeedServiceProtocol.swift
    DatabaseManagerProtocol.swift
    StorageServiceProtocol.swift
    ThermalMonitorProtocol.swift
  Services/
    CaptureEngine.swift                ← @unchecked Sendable, AVCaptureSession
    CameraService.swift                ← @MainActor @Observable, UI-facing
    RecordingEngine.swift              ← @unchecked Sendable, AVAssetWriter
    LocationService.swift              ← @MainActor @Observable, CLLocationManager
    SpeedService.swift                 ← @MainActor @Observable, speed conversion
    DatabaseManager.swift              ← Sendable, async GRDB wrapper
    StorageService.swift               ← File system, auto-cleanup
    VideoCompositionBuilder.swift      ← Static, builds AVMutableComposition
    VideoEditorService.swift           ← Trim/merge operations
    ShareService.swift                 ← UIActivityViewController
    ThermalMonitor.swift               ← @MainActor @Observable, notification observer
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
    CardStyle.swift
```

---

## 13. Testing Strategy

| What | How | Where |
|------|-----|-------|
| ViewModel logic | Unit tests with mock protocols | XCTest, `@MainActor` on test class |
| Database operations | Unit tests with in-memory GRDB | XCTest |
| Navigation | Verify coordinator path mutations | Unit tests |
| Concurrency safety | Thread Sanitiser during 30+ minute recording | Debug builds on device |
| Memory leaks | Instruments (Allocations, Leaks) | 30-minute session |
| Thermal resilience | 60-minute recording in direct sunlight | Real device, Accra afternoon |
| Battery efficiency | Instruments (Energy Log), target ≤ 15%/hour | Real device |
| End-to-end | Full flow: record → summary → playback → trim → share | TestFlight on device |

**Protocol-based testing:** Every service has a protocol. Tests inject mock implementations that return controlled data, eliminating the need for a real camera, GPS, or database.

---

## 14. Non-Functional Targets

| Metric | Target |
|--------|--------|
| Record-ready latency | < 3 seconds from tap |
| GPS lock | < 10 seconds (open sky) |
| Battery per hour | ≤ 15% (4,000 mAh, 50% brightness) |
| Storage at 1080p HEVC | ≤ 250 MB/hour |
| Trim (no re-encode) | < 5 seconds |
| Merge | < 10 seconds per minute of footage |
| Session completion rate | ≥ 90% |
| Crash-free rate | ≥ 99.5% |
| SSIM quality | ≥ 0.97 |
| Thermal stability | ≥ 60 minutes in direct sunlight |
| Data-race freedom | Zero Thread Sanitiser warnings |
| Footage loss on crash | ≤ 30 seconds (5-minute segments) |

---

## 15. Key Architectural Decisions

| # | Decision | Rationale |
|---|----------|-----------|
| 1 | MVVM-C over TCA/VIPER | Low boilerplate for solo developer; excellent SwiftUI fit; coordinators handle 3 distinct flows |
| 2 | Two-layer video pipeline | AVFoundation requires blocking GCD queues; SwiftUI requires `@MainActor`. Splitting into Engine + Service satisfies both. |
| 3 | `@unchecked Sendable` for engines | Actor executors cannot handle blocking `startRunning()`. GCD queue with documented invariant is the only safe option. |
| 4 | `Mutex` over actors for cross-thread flags | `isRecording` and `isMuted` are read on the sample buffer callback (nanosecond-critical path). `Mutex` is synchronous; actor `await` is not. |
| 5 | `Task.detached` for database I/O | GRDB operations are synchronous and blocking. `Task.detached` ensures they run off `@MainActor`. Only `dbQueue` (Sendable) is captured. |
| 6 | 5-minute video segments | Limits data loss on crash to 5 minutes. Moov atom written per segment makes each chunk independently playable. |
| 7 | `Loadable<T>` over boolean flags | Prevents impossible state combinations. Every async data load follows the same `.idle → .loading → .loaded/.failed` pattern. |
| 8 | Protocol-based DI | Every service has a protocol. ViewModels accept protocols, not concrete types. Enables unit testing without real hardware. |
| 9 | `nonisolated` delegates with `@MainActor` bridging | `CLLocationManagerDelegate` callbacks arrive on arbitrary threads. `nonisolated` + `Task { @MainActor in }` is the correct Swift concurrency bridge. |
| 10 | `DependencyContainer` as `@MainActor` (not `@Observable`) | It is a factory, not a view model. It holds services but publishes no state. `@Observable` would add unnecessary overhead. |
| 11 | GRDB.swift over SwiftData | SQLite gives full control over schema, queries, and migration. SwiftData's CloudKit constraints (no unique attributes, all optionals) are too restrictive. |
| 12 | Dark mode default | Dashcam use in vehicles benefits from reduced glare. Light mode available as a toggle. |
| 13 | Recording screen locked to landscape (`OrientationLock` + app delegate), rest of the app free | The phone sits sideways in a mount and BlackBox records landscape video; one layout to maintain. SwiftUI has no per-screen orientation API, so the app delegate reports a mask the screen sets on appear and resets on disappear. |

### Phase 2 video location preference

The recording view model reads the preference before opening the video writer, passes it to the capture HUD snapshot, and starts the place lookup service only when requested. Completed sessions store the nullable videoLocationEnabled field for sharing disclosure. Existing sessions retain unknown status.

### Intermediate stop visits

`TripTraceSampler` exposes its latest trusted GPS fix before route thinning so stationary samples can confirm arrival. `PlannedTripAutomation` owns the active trip’s `TripStopTracker`, shared by video and GPS-only recording. The tracker persists one encrypted snapshot per session and waypoint. The snapshot retains the observed arrival coordinate for departure and resume thresholds. The session foreign key cascades on deletion. Summary and History load visits alongside the confirmed itinerary.

### Trip templates

The `tripTemplate` table stores named plans independently from armed and recorded trips. `EncryptedPlannedTrips` shares payload encoding and waypoint validation, and binds template payloads to their own record type and ID. Planner and History reuse copy itinerary values into a draft. Confirmation produces a new plan identity.

### Scheduled trip starts

Schedule revisions own encrypted itinerary payloads. The existing trip controller and database claim bind a specific revision to a recording session in one transaction. Successful activation records the actual start separately. Location regions prompt verification, while a time check reconciles due schedules when the app can run. Scheduled starts use fresh fixes and GPS-only mode in the background. Stable reminder IDs and an event table allow notification requests to be reconciled without exposing endpoints in their content.

### GPS-only exports

`TripExportService` loads saved route evidence when the driver confirms a share or file export. PNG rendering uses the trip review metrics and offline route diagram. GPX uses the original fixes indexed by section boundaries. Both use temporary share files managed by `ShareService`.

### Incident suggestion pilot

`IncidentPilot` runs only in explicitly enabled Debug sessions. The active video lifecycle starts and stops motion sampling, and `IncidentSignalDetector` evaluates bounded samples without writing raw sensor streams. Pending candidates use per-trip storage with encrypted coordinates. Keep and dismiss resolve a pending candidate in a transaction, with keep inserting a bookmark under the candidate’s stable ID. Trip review checks available footage against the same excerpt window as bookmark trimming.

### Recovering a trip stopped at a waypoint

Startup recovery adopts the newest interrupted planned trip with an open visit as the paused trip owner. It reconstructs the stop tracker from saved visit snapshots. The recorder continues the same trace sequence after an explicit resume and records a boundary at the interruption. The session completion transaction closes any outstanding visits.
