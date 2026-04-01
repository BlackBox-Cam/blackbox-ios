# IMPLEMENTATION GUIDE

**BlackBox**

M1 — Project Setup and Architecture

Week 1 • 9 Tasks • ~8 Hours

## Before You Start

This guide walks you through setting up the BlackBox Xcode project from scratch. By the end, you will have a working app skeleton that compiles with strict concurrency checking, displays a tab bar with four placeholder screens driven by coordinators, has a working async SQLite database, and defines protocols for all services.

### What You Need

- A Mac running macOS 14 (Sonoma) or later
- Xcode 16 or later
- An Apple Developer account (free for now; paid needed later for TestFlight)
- An iPhone running iOS 18 or later connected to your Mac

### Estimated Time

Approximately 8 hours across Week 1.

## Task 1.1 — Create the Xcode Project

### Steps

1. Open Xcode → Create New Project → iOS → App → Next.
2. Product Name: **BlackBox**, Interface: **SwiftUI**, Language: **Swift**, Storage: **None**.
3. Configure project settings:
   - Minimum Deployments: **iOS 18.0**
   - Device Orientation: **Portrait only**
4. **Enable strict concurrency checking:**
   - Select the BlackBox target → Build Settings → search for "Strict Concurrency"
   - Set **Strict Concurrency Checking** to **Complete**
   - This catches all data-race issues at compile time from day one.
5. Create the folder structure:

```
BlackBox/
  App/
    BlackBoxApp.swift
  Models/
  Protocols/
  Services/
  Features/
    Home/
    Recording/
    SessionSummary/
    History/
    Player/
    Clips/
    Settings/
  UI/
```

6. Press Cmd+B to verify it builds.

## Task 1.2 — Add GRDB via Swift Package Manager

1. File → Add Package Dependencies
2. Paste: `https://github.com/groue/GRDB.swift`
3. Select "Up to Next Major Version" starting with 6.x.x
4. Add to the BlackBox target
5. Verify: add `import GRDB` to any file, press Cmd+B

## Task 1.3 — Define Database Models

All model structs are value types with `Sendable` members, so they are implicitly `Sendable`. We add explicit conformance for clarity.

### Session.swift (Models/)

```swift
import Foundation
import GRDB

struct Session: Codable, Identifiable, Sendable, Equatable {
    var id: String = UUID().uuidString
    var startTime: Date
    var endTime: Date?
    var status: String = "active"        // "active", "paused", "completed"
    var totalDistanceMetres: Double = 0
    var averageSpeedKmh: Double = 0
    var topSpeedKmh: Double = 0
    var totalFileSizeBytes: Int64 = 0
}

extension Session: FetchableRecord, PersistableRecord {
    static let databaseTableName = "session"
}
```

### LocationPoint.swift (Models/)

```swift
import Foundation
import GRDB

struct LocationPoint: Codable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var sessionId: String
    var latitude: Double
    var longitude: Double
    var altitudeMetres: Double?
    var speedKmh: Double
    var accuracyMetres: Double
    var timestamp: Date
    var isEstimated: Bool = false
}

extension LocationPoint: FetchableRecord, PersistableRecord {
    static let databaseTableName = "locationPoint"
}
```

### VideoChunk.swift (Models/)

```swift
import Foundation
import GRDB

struct VideoChunk: Codable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var sessionId: String
    var filePath: String
    var startTime: Date
    var endTime: Date
    var fileSizeBytes: Int64
    var codec: String               // "hevc" or "h264"
    var resolution: String          // "1920x1080" or "1280x720"
}

extension VideoChunk: FetchableRecord, PersistableRecord {
    static let databaseTableName = "videoChunk"
}
```

### EditedClip.swift (Models/)

```swift
import Foundation
import GRDB

struct EditedClip: Codable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var sourceSessionIds: String    // JSON array
    var sourceChunkIds: String      // JSON array
    var filePath: String
    var clipType: String            // "trimmed" or "merged"
    var startTime: Date
    var endTime: Date
    var durationSeconds: Double
    var fileSizeBytes: Int64
    var codec: String
    var resolution: String
    var createdAt: Date = Date()
}

extension EditedClip: FetchableRecord, PersistableRecord {
    static let databaseTableName = "editedClip"
}
```

### Loadable.swift (Models/)

```swift
import Foundation

/// Generic state enum for async data loading.
/// Replaces loose boolean flags with explicit states.
/// The Equatable constraint is conditional — Loadable works with any type,
/// and gains Equatable conformance automatically when Value is Equatable.
enum Loadable<Value> {
    case idle
    case loading
    case loaded(Value)
    case failed(String)
}

extension Loadable: Equatable where Value: Equatable {}
```

## Task 1.4 — Build DatabaseManager

`DatabaseManager` is `Sendable` (not `@Observable` — it doesn't publish UI state). All methods are `async` to avoid blocking the main thread.

### DatabaseManagerProtocol.swift (Protocols/)

```swift
import Foundation

protocol DatabaseManagerProtocol: Sendable {
    func saveSession(_ session: Session) async throws
    func fetchSession(id: String) async throws -> Session?
    func fetchAllSessions() async throws -> [Session]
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
```

### DatabaseManager.swift (Services/)

```swift
import Foundation
import GRDB

final class DatabaseManager: DatabaseManagerProtocol, Sendable {
    let dbQueue: DatabaseQueue

    /// All four tables the app requires. Used to check whether
    /// the schema already exists so we can skip creation on subsequent launches.
    private static let requiredTables: Set<String> = [
        "session", "locationPoint", "videoChunk", "editedClip"
    ]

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

        // Only run the migration if any required table is missing.
        // This turns every subsequent app launch into a single
        // lightweight read instead of a write transaction with DDL.
        if try !tablesExist() {
            try createTables()
        }
    }

    /// Returns `true` when every table in `requiredTables` already
    /// exists in the database. Uses a read-only transaction so it
    /// never takes a write lock.
    private func tablesExist() throws -> Bool {
        try dbQueue.read { db in
            let existingTables = try String.fetchSet(
                db,
                sql: """
                    SELECT name FROM sqlite_master
                    WHERE type = 'table' AND name IN (?, ?, ?, ?)
                    """,
                arguments: Array(Self.requiredTables)
            )
            return existingTables == Self.requiredTables
        }
    }

    /// Creates all four tables. Called only on the very first launch
    /// (or after the database file has been deleted).
    private func createTables() throws {
        try dbQueue.write { db in
            try db.create(table: "session") { t in
                t.column("id", .text).primaryKey()
                t.column("startTime", .datetime).notNull()
                t.column("endTime", .datetime)
                t.column("status", .text).notNull().defaults(to: "active")
                t.column("totalDistanceMetres", .double).defaults(to: 0)
                t.column("averageSpeedKmh", .double).defaults(to: 0)
                t.column("topSpeedKmh", .double).defaults(to: 0)
                t.column("totalFileSizeBytes", .integer).defaults(to: 0)
            }

            try db.create(table: "locationPoint") { t in
                t.column("id", .text).primaryKey()
                t.column("sessionId", .text).notNull()
                    .references("session", onDelete: .cascade)
                t.column("latitude", .double).notNull()
                t.column("longitude", .double).notNull()
                t.column("altitudeMetres", .double)
                t.column("speedKmh", .double).notNull()
                t.column("accuracyMetres", .double).notNull()
                t.column("timestamp", .datetime).notNull()
                t.column("isEstimated", .boolean).defaults(to: false)
            }

            try db.create(table: "videoChunk") { t in
                t.column("id", .text).primaryKey()
                t.column("sessionId", .text).notNull()
                    .references("session", onDelete: .cascade)
                t.column("filePath", .text).notNull()
                t.column("startTime", .datetime).notNull()
                t.column("endTime",

    // MARK: - Session

    func saveSession(_ session: Session) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in try session.save(db) }
        }.value
    }

    func fetchSession(id: String) async throws -> Session? {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in try Session.fetchOne(db, key: id) }
        }.value
    }

    func fetchAllSessions() async throws -> [Session] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try Session.order(Column("startTime").desc).fetchAll(db)
            }
        }.value
    }

    func deleteSession(id: String) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in _ = try Session.deleteOne(db, key: id) }
        }.value
    }

    func fetchMostRecentSession() async throws -> Session? {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try Session
                    .filter(Column("status") == "completed")
                    .order(Column("startTime").desc)
                    .fetchOne(db)
            }
        }.value
    }

    // MARK: - LocationPoint

    func saveLocationPoint(_ point: LocationPoint) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in try point.save(db) }
        }.value
    }

    func fetchLocationPoints(sessionId: String) async throws -> [LocationPoint] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try LocationPoint
                    .filter(Column("sessionId") == sessionId)
                    .order(Column("timestamp").asc)
                    .fetchAll(db)
            }
        }.value
    }

    // MARK: - VideoChunk

    func saveVideoChunk(_ chunk: VideoChunk) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in try chunk.save(db) }
        }.value
    }

    func fetchVideoChunks(sessionId: String) async throws -> [VideoChunk] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try VideoChunk
                    .filter(Column("sessionId") == sessionId)
                    .order(Column("startTime").asc)
                    .fetchAll(db)
            }
        }.value
    }

    // MARK: - EditedClip

    func saveEditedClip(_ clip: EditedClip) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in try clip.save(db) }
        }.value
    }

    func fetchAllClips() async throws -> [EditedClip] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try EditedClip.order(Column("createdAt").desc).fetchAll(db)
            }
        }.value
    }

    func deleteClip(id: String) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in _ = try EditedClip.deleteOne(db, key: id) }
        }.value
    }
}
```

## Task 1.5 — Build DependencyContainer

`@MainActor` class (not `@Observable`) with factory methods for ViewModels.

```swift
import Foundation

@MainActor
final class DependencyContainer {
    let database: DatabaseManager

    // Services will be added as they are built in later milestones:
    // let cameraService: CameraService
    // let locationService: LocationService
    // let speedService: SpeedService
    // let thermalMonitor: ThermalMonitor
    // let storageService: StorageService

    init() throws {
        self.database = try DatabaseManager()
    }

    // Factory methods for ViewModels (added as features are built):
    // func makeActiveSessionViewModel() -> ActiveSessionViewModel { ... }
    // func makeSessionSummaryViewModel(sessionId: String) -> SessionSummaryViewModel { ... }
    // func makeSessionHistoryViewModel() -> SessionHistoryViewModel { ... }
}
```

## Task 1.6 — Define Service Protocols

Create these files in the `Protocols/` folder. They will be implemented in later milestones.

### CameraServiceProtocol.swift

```swift
import AVFoundation

@MainActor
protocol CameraServiceProtocol {
    var isRunning: Bool { get }
    var currentPosition: AVCaptureDevice.Position { get }
    func start()
    func stop()
    func toggleCamera()
}
```

### LocationServiceProtocol.swift

```swift
import CoreLocation

@MainActor
protocol LocationServiceProtocol {
    var currentLocation: CLLocation? { get }
    var authorizationStatus: CLAuthorizationStatus { get }
    func requestPermission()
    func startUpdating()
    func stopUpdating()
}
```

### SpeedServiceProtocol.swift

```swift
import CoreLocation

@MainActor
protocol SpeedServiceProtocol {
    var currentSpeedKmh: Double { get }
    var currentSpeedFormatted: String { get }
    var topSpeedKmh: Double { get }
    func update(from location: CLLocation)
    func reset()
}
```

### ThermalMonitorProtocol.swift

```swift
import Foundation

@MainActor
protocol ThermalMonitorProtocol {
    var thermalState: ProcessInfo.ThermalState { get }
    var shouldThrottle: Bool { get }
    var shouldWarn: Bool { get }
    func startMonitoring()
    func stopMonitoring()
}
```

## Task 1.7 — Scaffold Coordinators and Navigation

### RecordingDestination.swift (Features/Recording/)

```swift
import Foundation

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

### RecordingCoordinator.swift (Features/Recording/)

```swift
import SwiftUI

@MainActor
@Observable
final class RecordingCoordinator {
    var path: [RecordingDestination] = []
    var sheet: RecordingSheet?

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
```

### Placeholder Views

Create placeholder views with `@State private` for any local state:

**HomeView.swift** (Features/Home/):
```swift
import SwiftUI

struct HomeView: View {
    let onStartRecording: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Button("Start Recording", action: onStartRecording)
                .font(.title2.bold())
                .frame(width: 200, height: 200)
                .background(.red)
                .foregroundStyle(.white)
                .clipShape(Circle())
            Text("Home Screen — placeholder")
                .foregroundStyle(.secondary)
            Spacer()
        }
        .navigationTitle("BlackBox")
    }
}
```

**SessionHistoryView.swift**, **SavedClipsView.swift**, **SettingsView.swift** — similar placeholders.

### CardStyle.swift (UI/)

A shared `ViewModifier` for the card styling pattern used across metric cards, warning banners, and info panels. Extracting repeated modifier chains avoids drift between screens.

```swift
import SwiftUI

private struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding()
            .background(.ultraThinMaterial)
            .clipShape(.rect(cornerRadius: 12))
    }
}

extension View {
    func cardStyle() -> some View {
        modifier(CardStyle())
    }
}
```

### MainTabView.swift (UI/)

```swift
import SwiftUI

struct MainTabView: View {
    let container: DependencyContainer

    var body: some View {
        TabView {
            Tab("Home", systemImage: "house.fill") {
                HomeTab(container: container)
            }
            Tab("History", systemImage: "clock.fill") {
                NavigationStack {
                    Text("Session History — placeholder")
                        .navigationTitle("History")
                }
            }
            Tab("Clips", systemImage: "film.stack.fill") {
                NavigationStack {
                    Text("Saved Clips — placeholder")
                        .navigationTitle("Clips")
                }
            }
            Tab("Settings", systemImage: "gearshape.fill") {
                NavigationStack {
                    Text("Settings — placeholder")
                        .navigationTitle("Settings")
                }
            }
        }
    }
}

struct HomeTab: View {
    @State private var coordinator = RecordingCoordinator()
    let container: DependencyContainer

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            HomeView(onStartRecording: { coordinator.startSession() })
                .navigationDestination(for: RecordingDestination.self) { dest in
                    switch dest {
                    case .activeSession:
                        Text("Active Session — placeholder")
                    case .sessionSummary(let id):
                        Text("Session Summary for \(id) — placeholder")
                    case .videoPlayer(let id):
                        Text("Video Player for \(id) — placeholder")
                    }
                }
        }
    }
}
```

## Task 1.8 — Configure App Permissions

In the BlackBox target → Info tab, add:

- **Privacy - Camera Usage Description:** "BlackBox needs the camera to record video of your journeys."
- **Privacy - Microphone Usage Description:** "BlackBox records audio with your video. You can mute it anytime."
- **Privacy - Location Always and When In Use Usage Description:** "BlackBox tracks your location to measure speed and distance while recording."
- **Privacy - Location When In Use Usage Description:** "BlackBox tracks your location to measure speed and distance while recording."
- **Privacy - Photo Library Additions Usage Description:** "BlackBox saves video clips to your photo library when you export."

In Signing & Capabilities → + Capability → Background Modes:
- ✅ Audio, AirPlay, and Picture in Picture
- ✅ Location updates

## Task 1.9 — App Entry Point

Uses `.task`-based initialisation instead of `try!` to handle database failures gracefully.

### BlackBoxApp.swift (App/)

```swift
import SwiftUI

@main
struct BlackBoxApp: App {
    @State private var container: DependencyContainer?
    @State private var launchError: Error?

    var body: some Scene {
        WindowGroup {
            if let container {
                MainTabView(container: container)
                    .preferredColorScheme(.dark)
            } else if let launchError {
                ContentUnavailableView(
                    "Unable to Start",
                    systemImage: "exclamationmark.triangle",
                    description: Text(launchError.localizedDescription)
                )
            } else {
                ProgressView("Starting BlackBox…")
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

## Milestone 1 Complete — Checkpoint

- [ ] App builds with **zero warnings** under `SWIFT_STRICT_CONCURRENCY = complete`
- [ ] App runs and shows a tab bar with four tabs
- [ ] Home tab tapping "Start Recording" pushes a placeholder via `RecordingCoordinator`
- [ ] Dark mode is default
- [ ] Folder structure matches Section 1.2 of the Implementation Plan
- [ ] Models/ contains 5 files (4 models + Loadable)
- [ ] Protocols/ contains 4 protocol files
- [ ] Services/ contains DatabaseManager.swift
- [ ] All `@State` properties are marked `private`
- [ ] `DependencyContainer` is `@MainActor` (not `@Observable`)
- [ ] `DatabaseManager` methods are `async`
- [ ] `Loadable` has conditional `Equatable` conformance (works with non-Equatable types like `AVPlayer`)
- [ ] `HomeTab` uses `$coordinator.path` directly — no `@Bindable` inside `body`
- [ ] UI/ contains `CardStyle.swift` shared `ViewModifier`
