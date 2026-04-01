# IMPLEMENTATION GUIDE

**BlackBox** — M3: GPS Tracking and Speed Analytics

Weeks 7–9 • 15 Tasks • ~24 Hours

## Before You Start

This milestone adds GPS tracking and speed analytics. By the end, the app records location every 2 minutes, displays live speed, and shows a full session summary.

**Prerequisites:** M2 complete — recording works on your iPhone.

---

## Week 7: Location Service

### Task 3.1 — Create LocationService

`@MainActor @Observable` class. Delegate callbacks arrive on arbitrary threads and must be bridged to `@MainActor`.

```swift
// Services/LocationService.swift
import CoreLocation

@MainActor
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate, LocationServiceProtocol {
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

    func requestPermission() { manager.requestAlwaysAuthorization() }
    func startUpdating() { manager.startUpdatingLocation() }
    func stopUpdating() { manager.stopUpdatingLocation() }

    // Delegate callbacks are nonisolated — called by the system on arbitrary threads.
    // We bridge to @MainActor via Task.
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

### Task 3.2 — Continuous Location Updates

Call `locationService.startUpdating()` when a session starts and `stopUpdating()` when it ends. The `currentLocation` property updates at ~1 Hz for real-time speed display.

### Task 3.3 — Two-Minute Interval Logging

Use a `Task`-based loop, not `Timer`:

```swift
// In ActiveSessionViewModel, add:
private var locationLogTask: Task<Void, Never>?

func startLocationLogging() {
    locationLogTask?.cancel()
    logCurrentLocation() // Log once immediately at session start

    locationLogTask = Task { [weak self] in
        while let self, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(120))
            guard !Task.isCancelled else { break }
            self.logCurrentLocation()
        }
    }
}

private func logCurrentLocation() {
    guard let loc = locationService.currentLocation,
          let sessionId = currentSessionId else { return }

    let point = LocationPoint(
        sessionId: sessionId,
        latitude: loc.coordinate.latitude,
        longitude: loc.coordinate.longitude,
        altitudeMetres: loc.altitude,
        speedKmh: max(0, loc.speed * 3.6),
        accuracyMetres: loc.horizontalAccuracy,
        timestamp: Date(),
        isEstimated: loc.horizontalAccuracy < 0
    )

    Task { try? await database.saveLocationPoint(point) }
}

// Cancel in stopSession() and log one final point:
// locationLogTask?.cancel()
// logCurrentLocation()
```

### Tasks 3.4–3.5 — GPS Signal Loss and Background Verification

If `horizontalAccuracy < 0`, the reading is invalid. The `logCurrentLocation()` method above already handles this by setting `isEstimated = true`. Background GPS works because `allowsBackgroundLocationUpdates = true` and the Location background mode is enabled.

---

## Week 8: Speed Tracking

### Task 3.6 — Create SpeedService

```swift
// Services/SpeedService.swift
import CoreLocation

@MainActor
@Observable
final class SpeedService: SpeedServiceProtocol {
    private(set) var currentSpeedKmh: Double = 0
    private(set) var currentSpeedFormatted: String = "0"
    private(set) var topSpeedKmh: Double = 0
    var usesMph: Bool = false

    func update(from location: CLLocation) {
        let speedKmh = max(0, location.speed * 3.6)
        currentSpeedKmh = speedKmh
        if speedKmh > topSpeedKmh { topSpeedKmh = speedKmh }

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

### Task 3.7 — Track and Persist Top Speed

Top speed is already tracked in memory by `SpeedService.topSpeedKmh`. We need to persist it at each 2-minute checkpoint so it survives a crash, and write the final value on session end.

```swift
// In ActiveSessionViewModel, update the location logging loop to also persist speed:

func startLocationLogging() {
    locationLogTask?.cancel()
    logCurrentLocation()

    locationLogTask = Task { [weak self] in
        while let self, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(120))
            guard !Task.isCancelled else { break }
            self.logCurrentLocation()
            await self.persistTopSpeed()
        }
    }
}

/// Writes the current top speed to the Session record in the database.
/// Called at each 2-minute checkpoint and on session end as a guard
/// against data loss from a crash.
private func persistTopSpeed() async {
    guard let sessionId = currentSessionId else { return }
    do {
        guard var session = try await database.fetchSession(id: sessionId) else { return }
        session.topSpeedKmh = speedService.topSpeedKmh
        try await database.saveSession(session)
    } catch {
        print("Failed to persist top speed: \(error)")
    }
}
```

### Task 3.8 — Calculate Average Speed on Session End

When the session ends, fetch all location points, filter out stationary readings (below 2 km/h), and compute the arithmetic mean. This runs via async database methods so it doesn't block the UI.

```swift
// In ActiveSessionViewModel, add:

/// Calculates average speed excluding stationary periods.
/// A speed below 2 km/h is treated as stationary (e.g., waiting at a traffic light).
private func calculateAverageSpeed(sessionId: String) async -> Double {
    do {
        let points = try await database.fetchLocationPoints(sessionId: sessionId)
        let movingPoints = points.filter { $0.speedKmh >= 2.0 }
        guard !movingPoints.isEmpty else { return 0 }
        let totalSpeed = movingPoints.map(\.speedKmh).reduce(0, +)
        return totalSpeed / Double(movingPoints.count)
    } catch {
        print("Failed to calculate average speed: \(error)")
        return 0
    }
}
```

### Task 3.9 — Calculate Total Distance

Iterate through location points in chronological order and sum the distance between each consecutive pair. Skip estimated points since their coordinates may be inaccurate.

```swift
// In ActiveSessionViewModel, add:
import CoreLocation

/// Calculates total distance by summing the straight-line distance
/// between each pair of consecutive non-estimated GPS points.
private func calculateTotalDistance(sessionId: String) async -> Double {
    do {
        let points = try await database.fetchLocationPoints(sessionId: sessionId)
        let validPoints = points.filter { !$0.isEstimated }
        guard validPoints.count >= 2 else { return 0 }

        var totalMetres: Double = 0
        for i in 1..<validPoints.count {
            let prev = CLLocation(
                latitude: validPoints[i - 1].latitude,
                longitude: validPoints[i - 1].longitude
            )
            let curr = CLLocation(
                latitude: validPoints[i].latitude,
                longitude: validPoints[i].longitude
            )
            totalMetres += curr.distance(from: prev)
        }
        return totalMetres
    } catch {
        print("Failed to calculate distance: \(error)")
        return 0
    }
}
```

Now wire both into `stopSession()`:

```swift
func stopSession() async -> String? {
    timerTask?.cancel()
    locationLogTask?.cancel()
    cameraService.stop()
    locationService.stopUpdating()

    guard let sessionId = currentSessionId else { return nil }

    // Log one final location point
    logCurrentLocation()

    // Calculate session analytics
    let avgSpeed = await calculateAverageSpeed(sessionId: sessionId)
    let totalDistance = await calculateTotalDistance(sessionId: sessionId)

    // Update session record
    do {
        guard var session = try await database.fetchSession(id: sessionId) else { return nil }
        session.status = "completed"
        session.endTime = Date()
        session.averageSpeedKmh = avgSpeed
        session.topSpeedKmh = speedService.topSpeedKmh
        session.totalDistanceMetres = totalDistance
        // totalFileSizeBytes is already accumulated as chunks are saved
        try await database.saveSession(session)
    } catch {
        print("Failed to update session: \(error)")
    }

    speedService.reset()
    sessionState = .idle
    return sessionId
}
```

### Task 3.10 — Wire Speed to HUD Overlay

The HUD overlay renderer (built in M2 Task 2.11) burns text into each video frame. We now replace the placeholder speed with the real value. Since the renderer runs on the data output GCD queue (background) but the speed value lives on `@MainActor`, we use a `Mutex` for safe cross-queue reads.

```swift
import Synchronization

// Add to ActiveSessionViewModel or a shared HUD state holder:
let hudSpeedText = Mutex<String>("0 km/h")

// Called after every speedService.update(from:) — still on @MainActor:
func updateHUDSpeed() {
    let text = speedService.usesMph
        ? "\(speedService.currentSpeedFormatted) mph"
        : "\(speedService.currentSpeedFormatted) km/h"
    hudSpeedText.withLock { $0 = text }
}

// In the HUD overlay renderer (runs on the data output GCD queue):
// Read the speed text safely via the Mutex:
let speedText = hudSpeedText.withLock { $0 }
// Draw speedText onto the video frame alongside the timestamp.
```

> **Why Mutex here?** The HUD renderer runs on a GCD queue, but the speed value is updated on `@MainActor`. A `Mutex<String>` lets both sides access the value safely — the lock is held for nanoseconds.

### Task 3.11 — Wire Speed to ActiveSessionView

Display the current speed prominently in the SwiftUI HUD overlay on the camera preview. This gives the driver a glanceable speed reading in real time, in addition to the value burned into the video.

```swift
// In ActiveSessionViewModel, add computed properties:
var currentSpeedFormatted: String {
    speedService.currentSpeedFormatted
}

var speedUnitLabel: String {
    speedService.usesMph ? "mph" : "km/h"
}

// In ActiveSessionView, update the speed display (LAYER 3 in the ZStack):
VStack(spacing: 4) {
    Text(viewModel.currentSpeedFormatted)
        .font(.system(size: 56, weight: .bold, design: .monospaced))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 8)
    Text(viewModel.speedUnitLabel)
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.7))
}
.offset(y: -80)
```

Also call `updateHUDSpeed()` after every `speedService.update(from:)` to keep the burned-in overlay in sync with the SwiftUI display.

---

## Week 9: Session Summary

### Task 3.12 — Build SessionSummaryView

The summary screen appears immediately after the user ends a session. It shows six metrics in a 2×3 grid and provides Play, Share, and Delete actions via closures (never references the coordinator directly).

```swift
// Features/SessionSummary/SessionSummaryView.swift
import SwiftUI

struct SessionSummaryView: View {
    @State private var viewModel: SessionSummaryViewModel
    @State private var showDeleteConfirmation = false

    let onPlay: () -> Void
    let onShare: () -> Void
    let onDismiss: () -> Void

    init(
        viewModel: SessionSummaryViewModel,
        onPlay: @escaping () -> Void,
        onShare: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onPlay = onPlay
        self.onShare = onShare
        self.onDismiss = onDismiss
    }

    var body: some View {
        Group {
            switch viewModel.session {
            case .idle, .loading:
                ProgressView("Loading summary...")
            case .loaded(let session):
                summaryContent(session)
            case .failed(let message):
                ContentUnavailableView(
                    "Could not load session",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            }
        }
        .navigationTitle("Session Summary")
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Done") { onDismiss() }
            }
        }
        .task { viewModel.onAppear() }
        .alert("Delete this session?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    await viewModel.deleteSession()
                    onDismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete the recording and all location data.")
        }
    }

    private func summaryContent(_ session: Session) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                LazyVGrid(columns: [
                    GridItem(.flexible()), GridItem(.flexible())
                ], spacing: 16) {
                    MetricCard(title: "Duration",
                        value: formatDuration(session.startTime, session.endTime),
                        icon: "clock")
                    MetricCard(title: "Distance",
                        value: formatDistance(session.totalDistanceMetres),
                        icon: "road.lanes")
                    MetricCard(title: "Avg Speed",
                        value: String(format: "%.0f km/h", session.averageSpeedKmh),
                        icon: "speedometer")
                    MetricCard(title: "Top Speed",
                        value: String(format: "%.0f km/h", session.topSpeedKmh),
                        icon: "gauge.with.needle.fill")
                    MetricCard(title: "GPS Points",
                        value: "\(viewModel.locationPointCount)",
                        icon: "location")
                    MetricCard(title: "File Size",
                        value: formatBytes(session.totalFileSizeBytes),
                        icon: "doc")
                }
                .padding(.horizontal)

                HStack(spacing: 16) {
                    Button(action: onPlay) {
                        Label("Play", systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(action: onShare) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) { showDeleteConfirmation = true } label: {
                        Label("Delete", systemImage: "trash")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
    }

    private func formatDuration(_ start: Date, _ end: Date?) -> String {
        let s = Int((end ?? Date()).timeIntervalSince(start))
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    private func formatDistance(_ m: Double) -> String {
        m >= 1000 ? String(format: "%.1f km", m / 1000) : String(format: "%.0f m", m)
    }

    private func formatBytes(_ b: Int64) -> String {
        let mb = Double(b) / 1_048_576
        return mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : String(format: "%.0f MB", mb)
    }
}

/// Reusable metric card for session summary grids.
/// POD view (only let properties) — uses fast memcmp diffing.
/// The icon is decorative (meaning conveyed by title), so it is
/// hidden from VoiceOver. The card is grouped so VoiceOver reads
/// "value, title" as a single element.
struct MetricCard: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(value).font(.title3.bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
        .frame(maxWidth: .infinity)
        .cardStyle()
    }
}
```

### Task 3.13 — Build SessionSummaryViewModel

Loads the session record and associated counts from the database. Uses `Loadable<Session>` for state. The delete action removes the session, all its chunks from disk, and all related database records (cascade handles location points and chunks in the DB).

```swift
// Features/SessionSummary/SessionSummaryViewModel.swift

@MainActor
@Observable
final class SessionSummaryViewModel {
    private(set) var session: Loadable<Session> = .idle
    private(set) var locationPointCount: Int = 0
    private(set) var chunkCount: Int = 0

    private let sessionId: String
    private let database: DatabaseManagerProtocol
    private var loadTask: Task<Void, Never>?

    init(sessionId: String, database: DatabaseManagerProtocol) {
        self.sessionId = sessionId
        self.database = database
    }

    func onAppear() {
        guard case .idle = session else { return }
        session = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                guard let result = try await database.fetchSession(id: sessionId) else {
                    session = .failed("Session not found")
                    return
                }
                let points = try await database.fetchLocationPoints(sessionId: sessionId)
                let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
                try Task.checkCancellation()

                locationPointCount = points.count
                chunkCount = chunks.count
                session = .loaded(result)
            } catch is CancellationError {
                // ignore
            } catch {
                session = .failed(error.localizedDescription)
            }
        }
    }

    func deleteSession() async {
        // Delete chunk files from disk
        if let chunks = try? await database.fetchVideoChunks(sessionId: sessionId) {
            let fm = FileManager.default
            for chunk in chunks {
                try? fm.removeItem(atPath: chunk.filePath)
            }
        }
        // Cascade delete removes location points and chunks from DB
        try? await database.deleteSession(id: sessionId)
    }

    deinit { loadTask?.cancel() }
}
```

### Task 3.14 — Wire RecordingCoordinator Flow

Connect the recording flow end-to-end. After the user ends a session, the coordinator pushes the summary screen. From there, the user can play, share, or dismiss back to Home.

Update the `navigationDestination` in `MainTabView`'s home tab:

```swift
// In MainTabView, inside homeTab:
.navigationDestination(for: RecordingDestination.self) { dest in
    switch dest {
    case .activeSession:
        ActiveSessionView(
            viewModel: container.makeActiveSessionViewModel(),
            onSessionEnded: { sessionId in
                // Replace path so user cannot navigate back to active session
                coordinator.showSummary(sessionId: sessionId)
            }
        )
    case .sessionSummary(let id):
        SessionSummaryView(
            viewModel: container.makeSessionSummaryViewModel(sessionId: id),
            onPlay: { coordinator.showPlayer(sessionId: id) },
            onShare: {
                // Will be wired in M5 — placeholder for now
                print("Share tapped for session \(id)")
            },
            onDismiss: { coordinator.popToRoot() }
        )
    case .videoPlayer(let id):
        VideoPlayerView(
            viewModel: container.makeVideoPlayerViewModel(sessionId: id)
        )
    }
}
```

Add factory methods to `DependencyContainer` if not already present:

```swift
// In App/DependencyContainer.swift:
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

func makeVideoPlayerViewModel(sessionId: String) -> VideoPlayerViewModel {
    VideoPlayerViewModel(sessionId: sessionId, database: database)
}
```

### Task 3.15 — End-to-End Integration Test

Perform a real test drive of at least 15 minutes. **Thread Sanitiser must be enabled** (Edit Scheme → Run → Diagnostics).

**Checklist:**

1. Start a recording session. Camera preview appears, timer starts.
2. Drive 15+ minutes. Speed display updates in real time, matches speedometer within ±3 km/h.
3. Stop the session. Summary screen appears automatically.
4. Verify metrics: duration matches recording time, distance matches route, avg speed is reasonable, top speed matches fastest point, GPS points count is ~7–8 for 15 minutes, file size is ~60 MB at 1080p HEVC.
5. Tap Play — video plays back seamlessly with HUD overlay showing correct speed.
6. Check database for correct location point coordinates and timestamps.
7. Thread Sanitiser: **zero violations**.

---

## Milestone 3 Checkpoint

- [ ] Speed displayed in real time on recording screen
- [ ] Speed burned into video HUD overlay via Mutex
- [ ] Location points in DB every 2 minutes
- [ ] Top speed persisted at each checkpoint and on session end
- [ ] Average speed correctly calculated excluding stationary periods
- [ ] Total distance correctly calculated from GPS points
- [ ] Session Summary shows all 6 metrics with correct values
- [ ] `MetricCard` is an extracted POD struct with `accessibilityLabel` and `.cardStyle()`
- [ ] MetricCard icons hidden from VoiceOver (decorative)
- [ ] Session Summary action buttons have `minHeight: 44` for touch targets
- [ ] Coordinator navigates Home → Active Session → Summary → Player
- [ ] GPS works in background
- [ ] `LocationService` delegate methods are `nonisolated`
- [ ] `SpeedService` is `@MainActor @Observable`
- [ ] Location logging uses `Task` loop, not `Timer`
- [ ] Zero strict concurrency warnings
- [ ] Zero Thread Sanitiser violations in 15-minute real-world test
