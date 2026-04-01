# BlackBox — Architecture, Concurrency & SwiftUI Patterns Review

**Version 1.0 — March 2026**
**Reviewed against:** PRD v1.6, Implementation Plan, M1–M7 Guides
**Skills applied:** swift-architecture-skill, swift-concurrency, swift-patterns

---

## Executive Summary

The BlackBox project picks MVVM-C (MVVM + Coordinators) as its architecture. This is a **fit** for the project's constraints — SwiftUI-first with UIKit bridges, medium state complexity, solo developer, iOS 18+ target. However, the implementation guides contain **critical concurrency and data-race issues** that will cause crashes, undefined behaviour, or Swift 6 compile failures. The guides also deviate from modern SwiftUI best practices in several places.

This review organises findings into three sections, then provides corrected code for every affected service and view pattern.

---

## 1. Architecture Fit Check

### 1.1 Context Captured

| Factor | Value |
|---|---|
| Task type | New project (greenfield) |
| UI stack | SwiftUI + UIKit-backed views (AVFoundation camera, AVPlayerViewController) |
| Scope | App-wide, 7 screens, 7 services |
| State complexity | Medium — session state machine, long-running background recording |
| Effect orchestration | Camera capture, GPS, audio session, thermal monitoring — all long-lived |
| Team | Solo developer, personal project |
| Target | iOS 18+, Swift 5.9+ |
| Dependencies | GRDB.swift only |

### 1.2 Fit Result: **MVVM + Coordinator → fit**

**Reasons:**

1. **SwiftUI fit is excellent for MVVM** — `@Observable` ViewModels bind cleanly to SwiftUI views. The two UIKit bridges (camera preview, video player) are isolated wrappers that don't need a UIKit-native architecture.
2. **Coordinators add value here** — the app has three distinct navigation flows (Recording flow, History flow, Editing flow) and mixed presentation patterns (push, full-screen cover, sheets). Value-type coordinator navigation state bound to `NavigationStack` keeps routing testable without over-engineering.
3. **Boilerplate is low** — solo developer on a personal project benefits from MVVM's minimal ceremony. TCA or Clean Architecture would add structure that isn't justified for this scope.
4. **Services are the real workhorses** — the architecture correctly separates long-lived services (CameraService, LocationService, etc.) from screen-level ViewModels. This is the right call for a dashcam app where background work outlives any single screen.

### 1.3 Architecture Recommendations

**Keep the MVVM + Coordinator plan, but apply these refinements:**

**a) Drop the `DependencyContainer` as an `@Observable` class.** It holds services — it doesn't publish state. Make it a `@MainActor` class with factory methods instead.

**b) Make all ViewModels `@MainActor @Observable final class`.** This is the modern MVVM pattern for iOS 17+. Every ViewModel in the implementation guides is missing `@MainActor`, which is the single biggest concurrency gap.

**c) Model coordinator navigation as value-type state.** The guides mention coordinators but never show `NavigationStack(path:)` bindings. The placeholder views use standalone `NavigationStack` per tab with no shared path — this means the coordinator has no state to manage. Fix this by having each coordinator own a `path` array and a `sheet` optional.

**d) Use protocol-based dependency injection for services.** The current guides inject concrete service classes directly. For testability, define protocols for each service and inject those.

---

## 2. Concurrency Findings (Critical)

These findings are ordered by severity. Every item marked **CRITICAL** will cause data races in production or will fail to compile under Swift 6 strict concurrency.

### 2.1 CRITICAL — CameraService Has Unprotected Shared Mutable State

**Location:** M2 guide, Tasks 2.1–2.5

**Problem:** `CameraService` is an `@Observable` class with mutable properties (`isRunning`, `currentPosition`, `videoInput`, `recordingEngine`) that are written from `sessionQueue` (a GCD background queue) and read from the main thread by SwiftUI. There is no isolation protecting these properties. This is a textbook data race.

```swift
// CURRENT (broken) — properties written from sessionQueue, read from main thread
@Observable
class CameraService {
    let captureSession = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private var currentPosition: AVCaptureDevice.Position = .back  // ← data race
    private var videoInput: AVCaptureDeviceInput?                  // ← data race
    var isRunning = false                                          // ← data race
    var recordingEngine: RecordingEngine?                          // ← data race
    ...
}
```

**Why GCD queues are still needed:** AVFoundation requires a dedicated serial queue for capture session configuration. You cannot replace `sessionQueue` with an actor because `AVCaptureSession.startRunning()` blocks the calling thread, which is illegal on an actor's executor. The GCD queue must stay.

**Fix:** Split the service into two layers:

1. A **non-isolated engine** that wraps AVFoundation and runs entirely on its own GCD queue (never touched by SwiftUI).
2. A **`@MainActor @Observable` state class** that the UI binds to, updated from the engine via `MainActor.run`.

```swift
// CORRECTED

// Layer 1: AVFoundation engine — runs on its own serial queue, never @Observable
final class CaptureEngine: @unchecked Sendable {
    // Safety invariant: all mutable state is accessed exclusively on sessionQueue.
    // This class is @unchecked Sendable because the serial queue provides
    // the synchronisation guarantee that the compiler cannot verify.

    let captureSession = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private let dataOutputQueue = DispatchQueue(label: "camera.data.queue")
    private var currentPosition: AVCaptureDevice.Position = .back
    private var videoInput: AVCaptureDeviceInput?
    private var audioOutput: AVCaptureAudioDataOutput?

    func configure(
        defaultPosition: AVCaptureDevice.Position,
        delegate: AVCaptureVideoDataOutputSampleBufferDelegate
                 & AVCaptureAudioDataOutputSampleBufferDelegate
    ) {
        sessionQueue.async { [self] in
            captureSession.beginConfiguration()
            captureSession.sessionPreset = .high
            currentPosition = defaultPosition

            guard let camera = AVCaptureDevice.default(
                .builtInWideAngleCamera, for: .video, position: defaultPosition
            ), let input = try? AVCaptureDeviceInput(device: camera),
              captureSession.canAddInput(input) else { return }

            captureSession.addInput(input)
            videoInput = input

            let videoOutput = AVCaptureVideoDataOutput()
            if captureSession.canAddOutput(videoOutput) {
                captureSession.addOutput(videoOutput)
                videoOutput.setSampleBufferDelegate(delegate, queue: dataOutputQueue)
            }

            let audio = AVCaptureAudioDataOutput()
            if captureSession.canAddOutput(audio) {
                captureSession.addOutput(audio)
                audio.setSampleBufferDelegate(delegate, queue: dataOutputQueue)
                audioOutput = audio
            }

            captureSession.commitConfiguration()
        }
    }

    func start(completion: @escaping @Sendable () -> Void) {
        sessionQueue.async { [self] in
            if !captureSession.isRunning {
                captureSession.startRunning()
                completion()
            }
        }
    }

    func stop(completion: @escaping @Sendable () -> Void) {
        sessionQueue.async { [self] in
            if captureSession.isRunning {
                captureSession.stopRunning()
                completion()
            }
        }
    }

    func toggleCamera(completion: @escaping @Sendable (AVCaptureDevice.Position) -> Void) {
        sessionQueue.async { [self] in
            let newPosition: AVCaptureDevice.Position =
                (currentPosition == .back) ? .front : .back

            guard let newCamera = AVCaptureDevice.default(
                .builtInWideAngleCamera, for: .video, position: newPosition
            ), let newInput = try? AVCaptureDeviceInput(device: newCamera) else { return }

            captureSession.beginConfiguration()
            if let old = videoInput { captureSession.removeInput(old) }
            if captureSession.canAddInput(newInput) {
                captureSession.addInput(newInput)
                videoInput = newInput
                currentPosition = newPosition
            }
            captureSession.commitConfiguration()
            completion(newPosition)
        }
    }
}

// Layer 2: UI-facing state — @MainActor, safe for SwiftUI binding
@MainActor
@Observable
final class CameraService {
    private(set) var isRunning = false
    private(set) var currentPosition: AVCaptureDevice.Position = .back

    let engine = CaptureEngine()

    func start() {
        engine.start { [weak self] in
            Task { @MainActor in self?.isRunning = true }
        }
    }

    func stop() {
        engine.stop { [weak self] in
            Task { @MainActor in self?.isRunning = false }
        }
    }

    func toggleCamera() {
        engine.toggleCamera { [weak self] newPosition in
            Task { @MainActor in self?.currentPosition = newPosition }
        }
    }
}
```

**`@unchecked Sendable` justification:** `CaptureEngine` uses a serial `DispatchQueue` to protect all mutable state. The compiler cannot verify this, so `@unchecked Sendable` is required. This is an acceptable use — AVFoundation mandates GCD queues. File a follow-up to audit this class if migrating to Swift 6 strict mode.

### 2.2 CRITICAL — RecordingEngine Has Unprotected Mutable State

**Location:** M2 guide, Task 2.6

**Problem:** `RecordingEngine` has `isRecording`, `isMuted`, `sessionStartTime`, `assetWriter`, `videoWriterInput`, `audioWriterInput` — all mutated from the data output queue callback and read from the main thread (to check mute state, trigger segment rotation, etc.).

**Fix:** Use `Mutex` (iOS 18+) for the mutable flags, since they need synchronous access from the data output callback (which is not an async context):

```swift
import Synchronization

final class RecordingEngine: @unchecked Sendable {
    // Safety invariant: assetWriter and inputs are only accessed from
    // the data output queue. Flags use Mutex for cross-queue reads.

    private var assetWriter: AVAssetWriter?
    private var videoWriterInput: AVAssetWriterInput?
    private var audioWriterInput: AVAssetWriterInput?
    private var sessionStartTime: CMTime?
    private(set) var currentChunkURL: URL?

    private let _isRecording = Mutex<Bool>(false)
    private let _isMuted = Mutex<Bool>(false)

    var isRecording: Bool { _isRecording.withLock { $0 } }
    var isMuted: Bool { _isMuted.withLock { $0 } }

    func setMuted(_ muted: Bool) {
        _isMuted.withLock { $0 = muted }
    }

    func startWriting(to outputURL: URL, width: Int, height: Int, useHEVC: Bool) throws {
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

        let codec: AVVideoCodecType = useHEVC ? .hevc : .h264
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: width * height * 4,
                AVVideoProfileLevelKey: useHEVC
                    ? kVTProfileLevel_HEVC_Main_AutoLevel
                    : AVVideoProfileLevelH264HighAutoLevel,
            ]
        ]

        let videoInput = AVAssetWriterInput(
            mediaType: .video, outputSettings: videoSettings
        )
        videoInput.expectsMediaDataInRealTime = true

        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
        ]
        let audioInput = AVAssetWriterInput(
            mediaType: .audio, outputSettings: audioSettings
        )
        audioInput.expectsMediaDataInRealTime = true

        if writer.canAdd(videoInput) { writer.add(videoInput) }
        if writer.canAdd(audioInput) { writer.add(audioInput) }

        self.assetWriter = writer
        self.videoWriterInput = videoInput
        self.audioWriterInput = audioInput
        self.currentChunkURL = outputURL
        self.sessionStartTime = nil
        _isRecording.withLock { $0 = true }
    }

    func appendVideoSample(_ sampleBuffer: CMSampleBuffer) {
        guard _isRecording.withLock({ $0 }),
              let writer = assetWriter,
              let input = videoWriterInput,
              input.isReadyForMoreMediaData else { return }

        if sessionStartTime == nil {
            let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            sessionStartTime = timestamp
            writer.startWriting()
            writer.startSession(atSourceTime: timestamp)
        }
        input.append(sampleBuffer)
    }

    func appendAudioSample(_ sampleBuffer: CMSampleBuffer) {
        guard _isRecording.withLock({ $0 }),
              !_isMuted.withLock({ $0 }),
              let input = audioWriterInput,
              input.isReadyForMoreMediaData,
              sessionStartTime != nil else { return }
        input.append(sampleBuffer)
    }

    func stopWriting() async -> URL? {
        guard _isRecording.withLock({ $0 }), let writer = assetWriter else { return nil }
        _isRecording.withLock { $0 = false }
        videoWriterInput?.markAsFinished()
        audioWriterInput?.markAsFinished()
        await writer.finishWriting()
        return currentChunkURL
    }
}
```

### 2.3 CRITICAL — All ViewModels Missing @MainActor

**Location:** All milestone guides

**Problem:** No ViewModel in any guide is annotated with `@MainActor`. This means:
- State mutations from async callbacks may happen off the main thread, causing SwiftUI crashes.
- Under Swift 6 strict concurrency, accessing `@Observable` properties from a non-isolated async context raises a compile error.

**Fix:** Every ViewModel must be `@MainActor @Observable final class`. Example for `ActiveSessionViewModel`:

```swift
@MainActor
@Observable
final class ActiveSessionViewModel {
    private(set) var sessionState: SessionState = .idle
    private(set) var elapsedSeconds: Int = 0
    private(set) var isMuted = false

    private let cameraService: CameraServiceProtocol
    private let locationService: LocationServiceProtocol
    private let speedService: SpeedServiceProtocol
    private let database: DatabaseManagerProtocol

    private var timerTask: Task<Void, Never>?
    private var currentSessionId: String?

    init(
        cameraService: CameraServiceProtocol,
        locationService: LocationServiceProtocol,
        speedService: SpeedServiceProtocol,
        database: DatabaseManagerProtocol
    ) {
        self.cameraService = cameraService
        self.locationService = locationService
        self.speedService = speedService
        self.database = database
    }

    enum SessionState: Equatable {
        case idle
        case recording
        case paused
        case completed(Session)
    }

    func startSession() {
        sessionState = .recording
        startElapsedTimer()
    }

    func pauseSession() {
        sessionState = .paused
        timerTask?.cancel()
    }

    func stopSession() async {
        timerTask?.cancel()
        // finalise chunks, calculate totals, update DB
    }

    func toggleMute() {
        isMuted.toggle()
    }

    private func startElapsedTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                self.elapsedSeconds += 1
            }
        }
    }

    deinit {
        timerTask?.cancel()
    }
}
```

**Key concurrency patterns applied:**
- `@MainActor` justification: all properties drive SwiftUI views (UI-bound state).
- `Task` with `[weak self]` for the elapsed timer — prevents retain cycle since ViewModel stores the task.
- `Task.isCancelled` checked in the loop — prevents swallowing `CancellationError`.
- `deinit` cancels stored task.

### 2.4 CRITICAL — LocationService Delegate Writes to @Observable State Off Main Actor

**Location:** M3 guide, Task 3.1

**Problem:** `CLLocationManagerDelegate` methods are called by the system on an arbitrary thread. The current code writes directly to `@Observable` properties (`currentLocation`, `authorizationStatus`) from these callbacks. SwiftUI reads these on `@MainActor`. This is a data race.

**Fix:** Make the delegate callbacks dispatch to the main actor:

```swift
@MainActor
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var currentLocation: CLLocation?
    private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
    }

    func requestPermission() {
        manager.requestAlwaysAuthorization()
    }

    func startUpdating() {
        manager.startUpdatingLocation()
    }

    func stopUpdating() {
        manager.stopUpdatingLocation()
    }

    // CLLocationManagerDelegate callbacks are nonisolated because they
    // are called by the system on an arbitrary thread.
    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard let location = locations.last else { return }
        Task { @MainActor [weak self] in
            self?.currentLocation = location
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.authorizationStatus = status
        }
    }
}
```

**Note:** The `nonisolated` keyword is required because `CLLocationManagerDelegate` methods cannot be isolated to `@MainActor` — they are called by the system. We bridge to main actor isolation via `Task { @MainActor in ... }`.

### 2.5 CRITICAL — SpeedService Written From Background, Read From UI

**Location:** M3 guide, Task 3.6

**Problem:** Same pattern — `SpeedService` properties are written from location callbacks and read by SwiftUI. No isolation.

**Fix:** Make it `@MainActor`:

```swift
@MainActor
@Observable
final class SpeedService {
    private(set) var currentSpeedKmh: Double = 0
    private(set) var currentSpeedFormatted: String = "0"
    private(set) var topSpeedKmh: Double = 0

    var usesMph: Bool = false

    func update(from location: CLLocation) {
        let speedKmh = max(0, location.speed * 3.6)
        currentSpeedKmh = speedKmh

        if speedKmh > topSpeedKmh {
            topSpeedKmh = speedKmh
        }

        if usesMph {
            currentSpeedFormatted = String(format: "%.0f", speedKmh * 0.621371)
        } else {
            currentSpeedFormatted = String(format: "%.0f", speedKmh)
        }
    }

    func reset() {
        currentSpeedKmh = 0
        currentSpeedFormatted = "0"
        topSpeedKmh = 0
    }
}
```

Since `LocationService` is now `@MainActor`, and the ViewModel that wires them together is `@MainActor`, calling `speedService.update(from:)` in response to location changes is already on the main actor — no boundary crossing needed.

### 2.6 HIGH — DatabaseManager Blocks Main Thread With Synchronous I/O

**Location:** M1 guide, Task 1.4

**Problem:** All GRDB operations (`dbQueue.write`, `dbQueue.read`) are synchronous and blocking. If a `@MainActor` ViewModel calls `database.saveSession()` directly, it blocks the main thread during the write. For small writes this may be tolerable, but for queries that scan many rows (e.g., `fetchAllSessions`, calculating total storage), this will hitch the UI.

**Fix:** Make DatabaseManager methods `async` and run them off the main actor:

```swift
final class DatabaseManager: Sendable {
    let dbQueue: DatabaseQueue  // DatabaseQueue is Sendable

    init() throws {
        let fileManager = FileManager.default
        let appSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dbPath = appSupport.appendingPathComponent("blackbox.sqlite")
        dbQueue = try DatabaseQueue(path: dbPath.path)
        try createTables()
    }

    // Async wrapper — runs GRDB work off the main actor
    func saveSession(_ session: Session) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in try session.save(db) }
        }.value
    }

    func fetchAllSessions() async throws -> [Session] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try Session.order(Column("startTime").desc).fetchAll(db)
            }
        }.value
    }

    // ... same pattern for all other methods ...

    private func createTables() throws {
        // same as current — runs synchronously during init only
    }
}
```

**`Task.detached` justification:** We need to ensure the blocking GRDB call runs off `@MainActor`. `Task.detached` explicitly opts out of the caller's isolation. We capture only `dbQueue` (which is `Sendable`), so no Sendable violations.

### 2.7 HIGH — DependencyContainer Uses `try!` in @State Initialiser

**Location:** M1 guide, Task 1.5 / Task 1.6

**Problem:** `@State private var container = try! DependencyContainer()` — if the database fails to initialise, the app crashes with no user-facing error. While the M1 guide acknowledges this ("which is the correct behaviour"), a better pattern exists.

**Fix:**

```swift
@main
struct BlackBoxApp: App {
    @State private var container: DependencyContainer?
    @State private var launchError: Error?

    var body: some Scene {
        WindowGroup {
            if let container {
                MainTabView()
                    .environment(container)
                    .preferredColorScheme(.dark)
            } else if let launchError {
                ContentUnavailableView(
                    "Unable to Start",
                    systemImage: "exclamationmark.triangle",
                    description: Text(launchError.localizedDescription)
                )
            } else {
                ProgressView()
                    .task { await initContainer() }
            }
        }
    }

    @MainActor
    private func initContainer() async {
        do {
            container = try DependencyContainer()
        } catch {
            launchError = error
        }
    }
}
```

### 2.8 HIGH — ThermalMonitor Notification Observer Without Proper Isolation

**Location:** M6 guide, Task 6.1

**Problem:** The `NotificationCenter.default.addObserver` closure captures `[weak self]` and mutates `thermalState` from whatever queue the notification fires on. Since ThermalMonitor is `@Observable`, SwiftUI reads `thermalState` on the main actor. The `queue: .main` parameter mitigates this for the observer, but the pattern is fragile and won't survive Swift 6 strict mode.

**Fix:** Make the whole class `@MainActor` and use `AsyncSequence`-based notification observation:

```swift
@MainActor
@Observable
final class ThermalMonitor {
    private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    var shouldThrottle: Bool { thermalState == .serious || thermalState == .critical }
    var shouldWarn: Bool { thermalState == .critical }

    private var observerTask: Task<Void, Never>?

    func startMonitoring() {
        thermalState = ProcessInfo.processInfo.thermalState
        observerTask?.cancel()
        observerTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: ProcessInfo.thermalStateDidChangeNotification
            ) {
                guard let self else { return }
                self.thermalState = ProcessInfo.processInfo.thermalState
            }
        }
    }

    func stopMonitoring() {
        observerTask?.cancel()
    }

    deinit {
        observerTask?.cancel()
    }
}
```

**Pattern applied:** `for await` over `NotificationCenter.notifications` is the modern replacement for `addObserver`. Combined with `[weak self]` and `guard let self`, the task ends when the monitor is deallocated. Since the class is `@MainActor`, all property writes happen on the main actor.

### 2.9 MEDIUM — Timer.publish in View Body Scope

**Location:** M2 guide, Task 2.5

**Problem:** `ActiveSessionView` declares `let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()` as a view property. This starts the timer immediately on view init, not on appear. Every time SwiftUI recreates the view struct (which can happen at any time), a new publisher is created.

**Fix:** Move the timer into the ViewModel as a `Task` (shown in section 2.3 above). The ViewModel's `startElapsedTimer()` method creates a cancellable `Task` that increments `elapsedSeconds` every second. The view just reads `viewModel.elapsedSeconds`.

### 2.10 MEDIUM — Segment Rotation Race Condition

**Location:** M2 guide, Task 2.10–2.11

**Problem:** The guide says "for a brief moment, both engines exist" during segment rotation, and suggests using `NSLock` to protect the `recordingEngine` property swap. Under Swift concurrency, using `NSLock` in an async context is problematic. The data output delegate runs synchronously on a GCD queue, so the lock works there, but reading `recordingEngine` from the ViewModel (potentially `@MainActor`) while holding the lock can deadlock.

**Fix:** Use `Mutex` (iOS 18+) for the engine reference:

```swift
// Inside CaptureEngine (already on its own serial queues)
private let currentEngine = Mutex<RecordingEngine?>(nil)

func rotateChunk(newChunkURL: URL, width: Int, height: Int, useHEVC: Bool) async {
    // Create new engine first
    let newEngine = RecordingEngine()
    try? newEngine.startWriting(
        to: newChunkURL, width: width, height: height, useHEVC: useHEVC
    )

    // Swap atomically — the delegate reads this via Mutex
    let oldEngine = currentEngine.withLock { engine in
        let old = engine
        engine = newEngine
        return old
    }

    // Finish old engine in the background
    if let url = await oldEngine?.stopWriting() {
        // Notify ViewModel to save chunk metadata
    }
}
```

---

## 3. SwiftUI Pattern Findings

### 3.1 HIGH — Services Created Inside Views as @State

**Location:** M2 guide, Task 2.5

**Problem:** `ActiveSessionView` creates `CameraService` as `@State private var cameraService = CameraService()`. This means the view owns the service lifetime. If the view is recreated by SwiftUI (which can happen during navigation), a new service is created. Services should be long-lived and injected, not owned by views.

**Fix:** Inject the ViewModel (which owns the services) into the view:

```swift
struct ActiveSessionView: View {
    // ViewModel is injected, not created here
    @State private var viewModel: ActiveSessionViewModel

    init(viewModel: ActiveSessionViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        ZStack {
            CameraPreviewRepresentable(
                session: viewModel.cameraService.engine.captureSession
            )
            .ignoresSafeArea()
            .onTapGesture(count: 2) {
                viewModel.toggleCamera()
            }
            // ... rest of UI reads from viewModel ...
        }
        .task { await viewModel.onAppear() }
    }
}
```

**Key pattern:** `@State` with an `@Observable` ViewModel that is initialised from outside via `init(viewModel:)`. The view calls `.task` for lifecycle-bound async work, not `.onAppear`.

### 3.2 HIGH — Using .onAppear/.onDisappear for Async Work

**Location:** M2 guide throughout

**Problem:** The guides use `.onAppear { cameraService.configure(); cameraService.start() }` and `.onDisappear { cameraService.stop() }`. For async work, `.task` should be used because it automatically cancels when the view disappears.

**Fix:**

```swift
.task {
    // Start camera and recording when view appears
    await viewModel.startSession()
}
// No .onDisappear needed for cancellation — .task handles it
// For explicit stop (user taps Stop), use the button action
```

For the camera specifically, startup involves async permission requests and configuration, making `.task` the right tool. If you need cleanup that isn't just cancellation (e.g., finalising the last chunk), use a separate action triggered by the Stop button, not `.onDisappear`.

### 3.3 HIGH — Coordinators Not Modelled as Navigation State

**Location:** M1 guide, Task 1.6

**Problem:** The implementation creates per-tab `NavigationStack` with no path binding. The "coordinators" mentioned in the architecture section are never implemented. The Home tab just has a standalone `NavigationStack { ... .navigationTitle("BlackBox") }` with no path. This means programmatic navigation (e.g., pushing from Home → ActiveSession → Summary) requires ad-hoc state management.

**Fix:** Implement a proper SwiftUI coordinator per tab:

```swift
// Recording flow destinations
enum RecordingDestination: Hashable {
    case activeSession
    case sessionSummary(sessionId: String)
    case videoPlayer(sessionId: String)
}

// Sheet presentations
enum RecordingSheet: Identifiable {
    case trim(sessionId: String)
    case shareConfirmation(fileURL: URL, fileSize: Int64)
    var id: String { "\(self)" }
}

@MainActor
@Observable
final class RecordingCoordinator {
    var path: [RecordingDestination] = []
    var sheet: RecordingSheet?

    private let container: DependencyContainer

    init(container: DependencyContainer) {
        self.container = container
    }

    func startSession() {
        path.append(.activeSession)
    }

    func showSummary(sessionId: String) {
        path = [.sessionSummary(sessionId: sessionId)]
    }

    func showPlayer(sessionId: String) {
        path.append(.videoPlayer(sessionId: sessionId))
    }

    func showTrim(sessionId: String) {
        sheet = .trim(sessionId: sessionId)
    }

    func dismissSheet() {
        sheet = nil
    }

    func popToRoot() {
        path.removeAll()
    }
}

// In HomeView's tab:
struct HomeTab: View {
    @State private var coordinator: RecordingCoordinator

    init(container: DependencyContainer) {
        _coordinator = State(
            wrappedValue: RecordingCoordinator(container: container)
        )
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        NavigationStack(path: $coordinator.path) {
            HomeView(onStartRecording: { coordinator.startSession() })
                .navigationDestination(for: RecordingDestination.self) { dest in
                    switch dest {
                    case .activeSession:
                        ActiveSessionView(
                            viewModel: makeActiveSessionViewModel(),
                            onSessionEnded: { sessionId in
                                coordinator.showSummary(sessionId: sessionId)
                            }
                        )
                    case .sessionSummary(let id):
                        SessionSummaryView(
                            viewModel: makeSessionSummaryViewModel(id: id),
                            onPlay: { coordinator.showPlayer(sessionId: id) },
                            onDismiss: { coordinator.popToRoot() }
                        )
                    case .videoPlayer(let id):
                        VideoPlayerView(
                            viewModel: makeVideoPlayerViewModel(id: id)
                        )
                    }
                }
        }
        .sheet(item: $coordinator.sheet) { sheet in
            switch sheet {
            case .trim(let id):
                TrimView(
                    sessionId: id,
                    onDismiss: { coordinator.dismissSheet() }
                )
            case .shareConfirmation(let url, let size):
                ShareConfirmationView(fileURL: url, fileSize: size)
            }
        }
    }
}
```

**Pattern applied:** Navigation state modelled as `Hashable` enums. Coordinator owns the path and sheet. Views receive closures for navigation events — they never reference the coordinator directly. `@Bindable` used to create bindings from `@Observable` coordinator.

### 3.4 MEDIUM — @State Not Marked Private

**Location:** Throughout all guides

**Problem:** Several `@State` properties are not marked `private`, violating the ownership rule that `@State` should always be private to make ownership explicit.

**Fix:** All `@State` declarations should be `@State private var ...`.

### 3.5 MEDIUM — Missing Explicit State Modelling

**Location:** All ViewModels

**Problem:** ViewModels use loose boolean flags (`isPaused`, `isRecording`, etc.) instead of an explicit state enum. This allows impossible state combinations (e.g., `isPaused = true` and `isRecording = false` simultaneously).

**Fix:** Use an enum for session state (shown in 2.3 above) and a `Loadable<T>` enum for async data loading:

```swift
enum Loadable<Value: Equatable>: Equatable {
    case idle
    case loading
    case loaded(Value)
    case failed(String)
}

// In SessionHistoryViewModel:
@MainActor
@Observable
final class SessionHistoryViewModel {
    private(set) var sessions: Loadable<[Session]> = .idle
    private var loadTask: Task<Void, Never>?

    private let database: DatabaseManagerProtocol

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    func onAppear() {
        guard case .idle = sessions else { return }
        loadSessions()
    }

    func loadSessions() {
        loadTask?.cancel()
        sessions = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await database.fetchAllSessions()
                try Task.checkCancellation()
                sessions = .loaded(result)
            } catch is CancellationError {
                // ignore
            } catch {
                sessions = .failed(error.localizedDescription)
            }
        }
    }

    deinit {
        loadTask?.cancel()
    }
}
```

### 3.6 MEDIUM — No Protocol Abstractions for Services

**Location:** M1 guide, DependencyContainer

**Problem:** All services are concrete classes with no protocol abstraction. This makes ViewModels impossible to unit test without a real database, camera, GPS, etc.

**Fix:** Define a protocol for each service:

```swift
protocol DatabaseManagerProtocol: Sendable {
    func saveSession(_ session: Session) async throws
    func fetchAllSessions() async throws -> [Session]
    func fetchSession(id: String) async throws -> Session?
    func deleteSession(id: String) async throws
    func fetchMostRecentSession() async throws -> Session?
    func saveLocationPoint(_ point: LocationPoint) async throws
    func fetchLocationPoints(sessionId: String) async throws -> [LocationPoint]
    func saveVideoChunk(_ chunk: VideoChunk) async throws
    func fetchVideoChunks(sessionId: String) async throws -> [VideoChunk]
    func saveEditedClip(_ clip: EditedClip) async throws
    func fetchAllClips() async throws -> [EditedClip]
    func deleteClip(id: String) async throws
}

protocol LocationServiceProtocol {
    var currentLocation: CLLocation? { get }
    var authorizationStatus: CLAuthorizationStatus { get }
    func requestPermission()
    func startUpdating()
    func stopUpdating()
}

protocol SpeedServiceProtocol {
    var currentSpeedKmh: Double { get }
    var currentSpeedFormatted: String { get }
    var topSpeedKmh: Double { get }
    func update(from location: CLLocation)
    func reset()
}

protocol CameraServiceProtocol {
    var isRunning: Bool { get }
    var currentPosition: AVCaptureDevice.Position { get }
    func start()
    func stop()
    func toggleCamera()
}
```

Then for tests:

```swift
@MainActor
final class StubCameraService: CameraServiceProtocol {
    var isRunning = false
    var currentPosition: AVCaptureDevice.Position = .back
    func start() { isRunning = true }
    func stop() { isRunning = false }
    func toggleCamera() {
        currentPosition = currentPosition == .back ? .front : .back
    }
}
```

### 3.7 LOW — Modern API Usage

**Location:** M2 guide, Task 2.5

The guides correctly use `foregroundStyle(.secondary)` and the iOS 18 `Tab` API. The `.onTapGesture(count: 2)` usage is appropriate since we need the double-tap count, which `Button` doesn't support. No changes needed here.

### 3.8 LOW — Performance: Formatters in the Render Path

**Location:** M2 guide (formatTime function), M3 guide (SpeedService)

`String(format:)` is called on every speed update. For a dashcam updating speed at ~1 Hz this is fine, but the pattern should use cached formatters for anything called more frequently. No immediate change needed — add a comment noting this is acceptable at 1 Hz.

---

## 4. Updated DependencyContainer

Based on all the fixes above, here is the corrected `DependencyContainer`:

```swift
@MainActor
final class DependencyContainer {
    let database: DatabaseManager
    let cameraService: CameraService
    let locationService: LocationService
    let speedService: SpeedService
    let thermalMonitor: ThermalMonitor
    let storageService: StorageService

    init() throws {
        self.database = try DatabaseManager()
        self.cameraService = CameraService()
        self.locationService = LocationService()
        self.speedService = SpeedService()
        self.thermalMonitor = ThermalMonitor()
        self.storageService = StorageService(database: database)
    }

    // Factory methods for ViewModels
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

    // ... factory methods for other ViewModels ...
}
```

**Changes from original:**
- `@MainActor` instead of `@Observable` (it's a factory, not a view model).
- All services created here and shared.
- Factory methods produce ViewModels with injected dependencies.
- No `@Observable` — the container doesn't publish state changes.

---

## 5. Checklist for Each Milestone

### M1 — Project Setup

- [ ] `DependencyContainer` is `@MainActor`, not `@Observable`
- [ ] Database models conform to `Sendable` (all are value types with Sendable members — verify GRDB types)
- [ ] `BlackBoxApp` uses `.task` for initialisation instead of `try!`
- [ ] Tab navigation uses `@Bindable` coordinator path bindings per tab
- [ ] All `@State` properties marked `private`

### M2 — Recording Pipeline

- [ ] `CaptureEngine` is `@unchecked Sendable` with documented safety invariant
- [ ] `CameraService` is `@MainActor @Observable` — only publishes UI state
- [ ] `RecordingEngine` uses `Mutex` for `isRecording`/`isMuted` flags
- [ ] `ActiveSessionViewModel` is `@MainActor @Observable final class`
- [ ] Elapsed timer uses `Task` with `[weak self]`, not `Timer.publish`
- [ ] Segment rotation uses `Mutex` for engine swap
- [ ] `.task` used instead of `.onAppear` for async camera setup
- [ ] AVAudioSession interruption handled with proper isolation

### M3 — GPS and Speed

- [ ] `LocationService` is `@MainActor @Observable`
- [ ] Delegate callbacks are `nonisolated` and dispatch to `@MainActor` via `Task`
- [ ] `SpeedService` is `@MainActor @Observable`
- [ ] 2-minute location logging uses `Task` with `Task.sleep`, not `Timer`
- [ ] `[weak self]` in all stored long-running tasks
- [ ] `Task.isCancelled` checked in location logging loop

### M4 — Playback and Editing

- [ ] `VideoPlayerViewModel` is `@MainActor @Observable final class`
- [ ] `VideoCompositionBuilder.build()` runs off main actor (it does CPU work)
- [ ] Trim/merge export uses progress reporting via `AsyncSequence` or polling
- [ ] `SavedClipsViewModel` uses `Loadable<[EditedClip]>` state enum
- [ ] Thumbnail generation runs off main actor

### M5 — Sharing and UI

- [ ] `HomeViewModel` is `@MainActor @Observable final class`
- [ ] `SettingsView` uses `@AppStorage` (correct in current guide)
- [ ] `RecordingCoordinator` owns navigation path and sheet state
- [ ] `HistoryCoordinator` owns its own path
- [ ] Auto-cleanup runs off main actor (it does file I/O)

### M6 — Thermal Testing

- [ ] `ThermalMonitor` is `@MainActor @Observable`
- [ ] Uses `for await` over `NotificationCenter.notifications` with `[weak self]`
- [ ] Thermal throttling dispatches capture format changes to `CaptureEngine`'s queue

### M7 — TestFlight

- [ ] No concurrency issues in release build (test with Thread Sanitiser enabled)
- [ ] Memory profiling confirms no retain cycles in services or ViewModels
- [ ] All `deinit` blocks cancel stored tasks

---

## 6. Swift 6 Readiness Recommendations

The project targets iOS 18+ and Swift 5.9+. To prepare for Swift 6 strict concurrency:

1. **Enable strict concurrency checking now:** In Xcode build settings, set `SWIFT_STRICT_CONCURRENCY = complete`. This surfaces all data-race warnings as errors during development rather than after migration.

2. **Consider `@MainActor` as default isolation:** For an iOS app where most code is UI-bound, setting `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` (Swift 6.2+) eliminates most false positives and reduces annotation burden.

3. **All value types are implicitly Sendable:** The GRDB model structs (`Session`, `LocationPoint`, `VideoChunk`, `EditedClip`) are structs with `Sendable` members — they're already safe. Verify by adding explicit `: Sendable` conformance.

4. **Audit `@unchecked Sendable` usage:** Only `CaptureEngine` and `RecordingEngine` should need it. Document the safety invariant (serial queue protects all mutable state) and file a follow-up to re-evaluate if actor-based alternatives become viable.

5. **Avoid `nonisolated(unsafe)` and `@preconcurrency`:** The current design should not need either escape hatch if the patterns above are followed.

---

## 7. Summary of Changes by File

| File | Change | Severity |
|---|---|---|
| `CameraService.swift` | Split into `CaptureEngine` (@unchecked Sendable) + `CameraService` (@MainActor @Observable) | Critical |
| `RecordingEngine.swift` | Add Mutex for shared flags; mark @unchecked Sendable | Critical |
| `ActiveSessionViewModel.swift` | Add @MainActor; use Task-based timer; inject services via protocols | Critical |
| `LocationService.swift` | Add @MainActor; mark delegate methods nonisolated; dispatch to MainActor | Critical |
| `SpeedService.swift` | Add @MainActor | Critical |
| `DatabaseManager.swift` | Make methods async; use Task.detached for blocking I/O; add Sendable | High |
| `DependencyContainer.swift` | Make @MainActor; remove @Observable; add factory methods | High |
| `BlackBoxApp.swift` | Replace try! with .task-based init; add error state | High |
| `ThermalMonitor.swift` | Add @MainActor; use AsyncSequence for notifications | High |
| `ActiveSessionView.swift` | Inject ViewModel; use .task not .onAppear; remove Timer.publish | High |
| All ViewModels | Add @MainActor @Observable final class; add Loadable state; add task cancellation | High |
| Navigation | Add RecordingCoordinator, HistoryCoordinator with path/sheet state | High |
| All Services | Add protocol abstractions for testability | Medium |
| All `@State` declarations | Add `private` modifier | Medium |
