# IMPLEMENTATION GUIDE

**BlackBox** — M5: Sharing, Export, and Full UI

Weeks 14–16 • 12 Tasks • ~23 Hours

## Before You Start

This milestone completes the app: sharing, all remaining screens, auto-cleanup, and polish. By the end, all 7 screens work and the app is feature-complete.

**Prerequisites:** M4 complete — playback, trimming, and merging work.

---

## Week 14: Sharing and Export

### Task 5.1 — Create ShareService

The share sheet must be presented from a `UIViewController`. We create a helper that finds the root view controller from the current window scene.

```swift
// Services/ShareService.swift
import UIKit

@MainActor
final class ShareService {

    /// Presents the system share sheet for the given file URL.
    /// Call from any @MainActor context (ViewModel or View action).
    func share(fileURL: URL) {
        let activityVC = UIActivityViewController(
            activityItems: [fileURL],
            applicationActivities: nil
        )

        guard let windowScene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let rootVC = windowScene.windows.first?.rootViewController
        else { return }

        // Required for iPad — prevents crash from missing popover anchor
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = rootVC.view
            popover.sourceRect = CGRect(
                x: rootVC.view.bounds.midX,
                y: rootVC.view.bounds.midY,
                width: 0, height: 0
            )
            popover.permittedArrowDirections = []
        }

        rootVC.present(activityVC, animated: true)
    }

    /// Presents the system document picker to export a file to the user's chosen location.
    func exportToFiles(fileURL: URL) {
        let picker = UIDocumentPickerViewController(forExporting: [fileURL])

        guard let windowScene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let rootVC = windowScene.windows.first?.rootViewController
        else { return }

        rootVC.present(picker, animated: true)
    }
}
```

### Task 5.2 — File Size Confirmation Before Sharing

Before invoking the share sheet, show a confirmation sheet with file name, duration, and size. Warn if the file exceeds 50 MB (relevant for sharing over mobile data).

```swift
// UI/ShareConfirmationView.swift
import SwiftUI

struct ShareConfirmationView: View {
    let fileName: String
    let duration: TimeInterval
    let fileSizeBytes: Int64
    let onShare: () -> Void
    let onExport: () -> Void
    let onCancel: () -> Void

    private var fileSizeMB: Double {
        Double(fileSizeBytes) / 1_048_576
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                // File icon — decorative, meaning conveyed by surrounding text
                Image(systemName: "film")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                // File info
                VStack(spacing: 8) {
                    Text(fileName)
                        .font(.headline)
                    Text(formatDuration(duration))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(formatBytes(fileSizeBytes))
                        .font(.title2.bold())
                }

                // Warning for large files
                if fileSizeMB > 50 {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                        Text("This file is over 50 MB. Sharing over mobile data may be slow.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(.yellow.opacity(0.1))
                    .clipShape(.rect(cornerRadius: 8))
                }

                Spacer()

                // Action buttons
                VStack(spacing: 12) {
                    Button(action: onShare) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(action: onExport) {
                        Label("Export to Files", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
            .navigationTitle("Share Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onCancel() }
                }
            }
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func formatBytes(_ b: Int64) -> String {
        let mb = Double(b) / 1_048_576
        return mb >= 1024
            ? String(format: "%.1f GB", mb / 1024)
            : String(format: "%.1f MB", mb)
    }
}
```

### Task 5.3 — Wire Share to All Entry Points

Add share functionality to `SessionSummaryView`, `VideoPlayerView`, and `SavedClipsView`. All go through the `ShareService` instance on `DependencyContainer`.

```swift
// Add shareService to DependencyContainer:
let shareService = ShareService()

// In SessionSummaryView, update the onShare closure:
// (wired through RecordingCoordinator)
case .sessionSummary(let id):
    SessionSummaryView(
        viewModel: container.makeSessionSummaryViewModel(sessionId: id),
        onPlay: { coordinator.showPlayer(sessionId: id) },
        onShare: {
            // Present share confirmation as a sheet
            coordinator.sheet = .shareSession(sessionId: id)
        },
        onDismiss: { coordinator.popToRoot() }
    )

// In VideoPlayerView, the toolbar share button:
ToolbarItem(placement: .secondaryAction) {
    Button("Share", systemImage: "square.and.arrow.up") {
        onShare?()  // Closure triggers coordinator sheet
    }
}

// In SavedClipsView, add a context menu to each clip row:
.contextMenu {
    Button("Share", systemImage: "square.and.arrow.up") {
        onShareClip?(clip)
    }
    Button("Export to Files", systemImage: "folder") {
        onExportClip?(clip)
    }
}
```

### Task 5.4 — Implement Export to Files

Already implemented in `ShareService.exportToFiles(fileURL:)` above. Wire it alongside the share button in each entry point. The `UIDocumentPickerViewController` presents in export mode — the user picks a save location and iOS copies the file there.

---

## Week 15: Complete UI Screens

### Task 5.5 — Build HomeViewModel

```swift
// Features/Home/HomeViewModel.swift
@MainActor
@Observable
final class HomeViewModel {
    private(set) var lastSession: Loadable<Session?> = .idle
    private(set) var totalStorageUsedBytes: Int64 = 0
    private let database: DatabaseManagerProtocol
    private var loadTask: Task<Void, Never>?

    var storageCapGB: Int {
        let stored = UserDefaults.standard.integer(forKey: "storageCapGB")
        return (1...50).contains(stored) ? stored : 10
    }

    var storageCapBytes: Int64 {
        Int64(storageCapGB) * 1_073_741_824
    }

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    func onAppear() {
        guard case .idle = lastSession else { return }
        loadData()
    }

    func refresh() {
        lastSession = .idle
        loadData()
    }

    private func loadData() {
        loadTask?.cancel()
        lastSession = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let session = try await database.fetchMostRecentSession()
                let allSessions = try await database.fetchAllSessions()
                let allClips = try await database.fetchAllClips()
                try Task.checkCancellation()

                let sessionStorage = allSessions.map(\.totalFileSizeBytes).reduce(0, +)
                let clipStorage = allClips.map(\.fileSizeBytes).reduce(0, +)
                totalStorageUsedBytes = sessionStorage + clipStorage

                lastSession = .loaded(session)
            } catch is CancellationError {
                // ignore
            } catch {
                lastSession = .failed(error.localizedDescription)
            }
        }
    }

    deinit { loadTask?.cancel() }
}
```

### Task 5.6 — Build HomeView

Full Home screen with start button, last session card, and storage bar.

```swift
// Features/Home/HomeView.swift
import SwiftUI

struct HomeView: View {
    @State private var viewModel: HomeViewModel
    let onStartRecording: () -> Void
    let onViewHistory: () -> Void
    let onViewClips: () -> Void

    init(
        viewModel: HomeViewModel,
        onStartRecording: @escaping () -> Void,
        onViewHistory: @escaping () -> Void,
        onViewClips: @escaping () -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onStartRecording = onStartRecording
        self.onViewHistory = onViewHistory
        self.onViewClips = onViewClips
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                Spacer(minLength: 40)

                // Start recording button
                Button(action: onStartRecording) {
                    VStack(spacing: 8) {
                        Image(systemName: "record.circle")
                            .font(.system(size: 64))
                        Text("Start Recording")
                            .font(.title3.bold())
                    }
                    .foregroundStyle(.white)
                    .frame(width: 200, height: 200)
                    .background(.red)
                    .clipShape(Circle())
                }
                .frame(minWidth: 56, minHeight: 56)

                // Last session card
                if case .loaded(let session) = viewModel.lastSession, let session {
                    lastSessionCard(session)
                }

                // Storage usage
                storageSection

                Spacer(minLength: 20)
            }
        }
        .navigationTitle("BlackBox")
        .task { viewModel.onAppear() }
    }

    private func lastSessionCard(_ session: Session) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Last Session")
                .font(.headline)

            HStack(spacing: 16) {
                Label(session.startTime.formatted(date: .abbreviated, time: .shortened),
                      systemImage: "calendar")
                Spacer()
                Label(formatDistance(session.totalDistanceMetres),
                      systemImage: "road.lanes")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                Label(String(format: "%.0f km/h avg", session.averageSpeedKmh),
                      systemImage: "speedometer")
                Spacer()
                Label(formatDuration(session.startTime, session.endTime),
                      systemImage: "clock")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(.rect(cornerRadius: 12))
        .padding(.horizontal)
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let usedGB = Double(viewModel.totalStorageUsedBytes) / 1_073_741_824
            let capGB = Double(viewModel.storageCapGB)
            let fraction = usedGB / capGB

            HStack {
                Text(String(format: "%.1f GB of %.0f GB used", usedGB, capGB))
                    .font(.subheadline)
                Spacer()
                if fraction > 0.9 {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                }
            }

            ProgressView(value: min(fraction, 1.0))
                .tint(fraction > 0.9 ? .red : .blue)

            if fraction > 0.9 {
                Text("Storage is nearly full. Oldest sessions will be auto-deleted if cleanup is enabled.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
    }

    private func formatDistance(_ m: Double) -> String {
        m >= 1000 ? String(format: "%.1f km", m / 1000) : String(format: "%.0f m", m)
    }

    private func formatDuration(_ start: Date, _ end: Date?) -> String {
        let s = Int((end ?? Date()).timeIntervalSince(start))
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}
```

### Task 5.7 — Build SessionHistoryView

Full scrollable list with swipe-to-delete, multi-select bulk delete via the Edit button, and navigation to session detail.

```swift
// Features/History/SessionHistoryView.swift
import SwiftUI

struct SessionHistoryView: View {
    @State private var viewModel: SessionHistoryViewModel
    @State private var selectedIds: Set<String> = []
    @State private var editMode: EditMode = .inactive

    let onSelectSession: (String) -> Void

    init(viewModel: SessionHistoryViewModel, onSelectSession: @escaping (String) -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.onSelectSession = onSelectSession
    }

    var body: some View {
        Group {
            switch viewModel.sessions {
            case .idle, .loading:
                ProgressView("Loading sessions...")
            case .loaded(let sessions):
                if sessions.isEmpty {
                    ContentUnavailableView(
                        "No Sessions Yet",
                        systemImage: "video.slash",
                        description: Text("Record your first drive to see it here.")
                    )
                } else {
                    sessionsList(sessions)
                }
            case .failed(let msg):
                ContentUnavailableView("Error", systemImage: "exclamationmark.triangle",
                    description: Text(msg))
            }
        }
        .navigationTitle("History")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if case .loaded(let s) = viewModel.sessions, !s.isEmpty {
                    EditButton()
                }
            }
            ToolbarItem(placement: .bottomBar) {
                if editMode == .active && !selectedIds.isEmpty {
                    Button("Delete \(selectedIds.count) Sessions", role: .destructive) {
                        Task {
                            for id in selectedIds {
                                await viewModel.deleteSession(id: id)
                            }
                            selectedIds.removeAll()
                            editMode = .inactive
                        }
                    }
                }
            }
        }
        .environment(\.editMode, $editMode)
        .task { viewModel.onAppear() }
    }

    private func sessionsList(_ sessions: [Session]) -> some View {
        List(sessions, selection: $selectedIds) { session in
            Button {
                onSelectSession(session.id)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.startTime.formatted(date: .abbreviated, time: .shortened))
                            .font(.headline)
                        HStack(spacing: 12) {
                            Label(formatDuration(session.startTime, session.endTime),
                                  systemImage: "clock")
                            Label(formatDistance(session.totalDistanceMetres),
                                  systemImage: "road.lanes")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Delete", role: .destructive) {
                    Task { await viewModel.deleteSession(id: session.id) }
                }
            }
        }
    }

    private func formatDuration(_ start: Date, _ end: Date?) -> String {
        let s = Int((end ?? Date()).timeIntervalSince(start))
        let h = s / 3600; let m = (s % 3600) / 60
        return h > 0 ? String(format: "%dh %dm", h, m) : String(format: "%dm", m)
    }

    private func formatDistance(_ m: Double) -> String {
        m >= 1000 ? String(format: "%.1f km", m / 1000) : String(format: "%.0f m", m)
    }
}
```

### Task 5.8 — Implement Auto-Cleanup

When auto-cleanup is enabled and total storage exceeds the user's cap, delete the oldest session (and all its chunks, location points, and associated clips) until under the cap. This runs as an async method after each chunk is finalised. File I/O runs off the main actor via `Task.detached`.

```swift
// Services/StorageService.swift
import Foundation

@MainActor
final class StorageService {
    private let database: DatabaseManagerProtocol

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    /// Check if auto-cleanup is enabled and enforce the storage cap.
    /// Called after each chunk is finalised during recording.
    func enforceStorageCapIfNeeded() async {
        let autoCleanup = UserDefaults.standard.bool(forKey: "autoCleanup")
        guard autoCleanup else { return }

        let capGB = UserDefaults.standard.integer(forKey: "storageCapGB")
        let capBytes = Int64(max(capGB, 1)) * 1_073_741_824

        do {
            try await enforceStorageCap(capBytes: capBytes)
        } catch {
            print("[StorageService] Auto-cleanup failed: \(error)")
        }
    }

    /// Delete the oldest sessions until total storage is under the cap.
    /// Deletes chunk files from disk, then removes the session from the DB
    /// (cascade handles location points and chunk records).
    private func enforceStorageCap(capBytes: Int64) async throws {
        var sessions = try await database.fetchAllSessions()
        var totalUsed = sessions.map(\.totalFileSizeBytes).reduce(0, +)

        // Also count edited clips
        let clips = try await database.fetchAllClips()
        totalUsed += clips.map(\.fileSizeBytes).reduce(0, +)

        // Sessions are sorted newest first, so .last is the oldest
        while totalUsed > capBytes {
            guard let oldest = sessions.last else { break }

            // Delete chunk files from disk (off main actor)
            let chunks = try await database.fetchVideoChunks(sessionId: oldest.id)
            await deleteFilesFromDisk(chunks.map(\.filePath))

            // Delete session from DB (cascades to chunks and location points)
            try await database.deleteSession(id: oldest.id)
            sessions.removeLast()

            // Recalculate
            totalUsed = sessions.map(\.totalFileSizeBytes).reduce(0, +)
            totalUsed += clips.map(\.fileSizeBytes).reduce(0, +)

            print("[StorageService] Auto-deleted session \(oldest.id) to free space")
        }
    }

    /// Delete files from disk off the main actor to avoid blocking UI.
    private func deleteFilesFromDisk(_ paths: [String]) async {
        await Task.detached {
            let fm = FileManager.default
            for path in paths {
                try? fm.removeItem(atPath: path)
            }
        }.value
    }

    /// Calculate total storage used by all sessions and clips.
    func calculateTotalStorage() async throws -> Int64 {
        let sessions = try await database.fetchAllSessions()
        let clips = try await database.fetchAllClips()
        let sessionBytes = sessions.map(\.totalFileSizeBytes).reduce(0, +)
        let clipBytes = clips.map(\.fileSizeBytes).reduce(0, +)
        return sessionBytes + clipBytes
    }

    /// Estimate remaining recording time based on the active codec's bitrate.
    /// Returns seconds of recording time remaining.
    func estimateRemainingTime(resolution: String) async throws -> TimeInterval {
        let totalUsed = try await calculateTotalStorage()
        let capGB = UserDefaults.standard.integer(forKey: "storageCapGB")
        let capBytes = Int64(max(capGB, 1)) * 1_073_741_824
        let remaining = max(0, capBytes - totalUsed)

        // Estimate bitrate based on resolution
        // 1080p HEVC ≈ 4 MB/min, 720p HEVC ≈ 2 MB/min
        let bytesPerSecond: Double = resolution == "1080p" ? 66_667 : 33_333
        return Double(remaining) / bytesPerSecond
    }
}
```

Wire the auto-cleanup call in `ActiveSessionViewModel` after each chunk is saved:

```swift
// In ActiveSessionViewModel, after saving a chunk to the database:
await storageService.enforceStorageCapIfNeeded()
```

---

## Week 16: Polish and Integration

### Task 5.9 — Implement Dark Mode Theming

Define a colour palette and apply dark mode as the app default. Add a light mode toggle in Settings that takes effect immediately.

```swift
// UI/Theme.swift
import SwiftUI

enum AppTheme {
    /// Returns the preferred colour scheme based on the user's setting.
    static var preferredColorScheme: ColorScheme? {
        let appearance = UserDefaults.standard.string(forKey: "appearance") ?? "dark"
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return .dark
        }
    }
}

// In BlackBoxApp.swift, apply the theme reactively:
@main
struct BlackBoxApp: App {
    @State private var container: DependencyContainer?
    @State private var launchError: Error?
    @AppStorage("appearance") private var appearance = "dark"

    var body: some Scene {
        WindowGroup {
            Group {
                if let container {
                    MainTabView(container: container)
                        .environment(container)
                        .preferredColorScheme(appearance == "light" ? .light : .dark)
                } else if let launchError {
                    ContentUnavailableView(
                        "Unable to Start",
                        systemImage: "exclamationmark.triangle",
                        description: Text(launchError.localizedDescription)
                    )
                } else {
                    ProgressView("Starting BlackBox...")
                        .task { await initContainer() }
                }
            }
        }
    }

    @MainActor
    private func initContainer() async {
        do { container = try DependencyContainer() }
        catch { launchError = error }
    }
}
```

Because `@AppStorage("appearance")` is reactive, changing the theme in Settings immediately updates the colour scheme across the entire app — no manual propagation needed.

### Task 5.10 — Validate Touch Targets

Audit every button on every screen. Buttons used during active driving (start, pause, stop, mute, double-tap area) must have a minimum touch target of 48×48 pt. The recording screen buttons should be 56×56 pt.

```swift
// In ActiveSessionView, verify all control buttons have adequate sizing:

// Mute button — already 56×56 from M2:
.frame(width: 56, height: 56)

// Pause button — already 72×72:
.frame(width: 72, height: 72)

// Stop button — already 56×56:
.frame(width: 56, height: 56)

// For any other buttons that are too small (e.g., toolbar items),
// add a minimum frame:
Button("Done") { onDismiss() }
    .frame(minWidth: 44, minHeight: 44)

// The double-tap area is the entire camera preview — already full screen.

// HomeView start button — already 200×200:
.frame(width: 200, height: 200)

// SessionHistoryView rows — List rows are naturally 44pt+ tall.
// No change needed.

// Settings — Form controls are naturally 44pt+.
// No change needed.

// SavedClipsView rows — List rows are naturally 44pt+ tall.
// No change needed.

// Session Summary action buttons — .borderedProminent style has adequate targets.
// Add minimum height to be safe:
Button(action: onPlay) {
    Label("Play", systemImage: "play.fill")
        .frame(maxWidth: .infinity, minHeight: 44)
}
.buttonStyle(.borderedProminent)
```

### Task 5.11 — Wire All Coordinator Flows

Verify every navigation path works end-to-end. Test each path and fix any broken transitions.

```swift
// Full navigation flow verification checklist:

// 1. Recording flow (RecordingCoordinator):
//    Home → tap Start → .activeSession
//    ActiveSession → tap Stop → .sessionSummary(id)
//    SessionSummary → tap Play → .videoPlayer(id)
//    SessionSummary → tap Share → .sheet(.shareSession(id))
//    SessionSummary → tap Done → popToRoot (back to Home)
//    VideoPlayer → back button → returns to Summary

// 2. History flow (HistoryCoordinator):
//    History tab → tap session → .sessionDetail(id)
//    SessionDetail → tap Play → .videoPlayer(id)
//    SessionDetail → tap Share → sheet
//    SessionDetail → swipe back → returns to History list
//    History → swipe-to-delete → removes session
//    History → Edit → multi-select → Delete → removes selected

// 3. Clips flow (EditingCoordinator):
//    Clips tab → tap clip → .clipPlayer(clipId)
//    ClipPlayer → back → returns to Clips list
//    Clips → swipe-to-delete → removes clip
//    Clips → Merge → select 2+ → Merge → new clip appears

// 4. Settings:
//    Settings tab → change resolution → persists
//    Settings → change theme → app appearance updates immediately
//    Settings → change speed unit → next recording uses new unit

// Create HistoryCoordinator if not already done:
// Navigation/HistoryCoordinator.swift

enum HistoryDestination: Hashable {
    case sessionDetail(sessionId: String)
    case videoPlayer(sessionId: String)
}

@MainActor
@Observable
final class HistoryCoordinator {
    var path: [HistoryDestination] = []

    func showDetail(sessionId: String) {
        path.append(.sessionDetail(sessionId: sessionId))
    }

    func showPlayer(sessionId: String) {
        path.append(.videoPlayer(sessionId: sessionId))
    }

    func pop() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    func popToRoot() {
        path.removeAll()
    }
}

// Wire in MainTabView History tab:
@State private var historyCoordinator = HistoryCoordinator()

Tab("History", systemImage: "clock.fill") {
    NavigationStack(path: $historyCoordinator.path) {
        SessionHistoryView(
            viewModel: container.makeSessionHistoryViewModel(),
            onSelectSession: { id in historyCoordinator.showDetail(sessionId: id) }
        )
        .navigationDestination(for: HistoryDestination.self) { dest in
            switch dest {
            case .sessionDetail(let id):
                SessionSummaryView(
                    viewModel: container.makeSessionSummaryViewModel(sessionId: id),
                    onPlay: { historyCoordinator.showPlayer(sessionId: id) },
                    onShare: { /* share sheet */ },
                    onDismiss: { historyCoordinator.popToRoot() }
                )
            case .videoPlayer(let id):
                VideoPlayerView(
                    viewModel: container.makeVideoPlayerViewModel(sessionId: id)
                )
            }
        }
    }
}
```

### Task 5.12 — Storage Display and Warnings

The Home screen already shows a storage bar (Task 5.6). Now add the warning and auto-pause behaviour during recording.

```swift
// In ActiveSessionViewModel, add storage monitoring:

/// Check available storage before writing each chunk.
/// Warn at 500 MB remaining, auto-pause at 100 MB.
func checkStorageBeforeChunk() async -> StorageStatus {
    do {
        let totalUsed = try await storageService.calculateTotalStorage()
        let capBytes = Int64(UserDefaults.standard.integer(forKey: "storageCapGB")) * 1_073_741_824
        let remaining = max(0, capBytes - totalUsed)
        let remainingMB = remaining / 1_048_576

        if remainingMB < 100 {
            return .critical   // Auto-pause recording
        } else if remainingMB < 500 {
            return .warning    // Show banner
        }
        return .ok
    } catch {
        return .ok // If we can't check, continue recording
    }
}

enum StorageStatus {
    case ok
    case warning    // < 500 MB remaining
    case critical   // < 100 MB remaining
}

// Published state for the UI:
private(set) var storageWarning: StorageStatus = .ok

// Call after each chunk is finalised:
storageWarning = await checkStorageBeforeChunk()
if storageWarning == .critical {
    // Auto-pause recording
    pauseSession()
}
```

In `ActiveSessionView`, show a warning banner:

```swift
// In ActiveSessionView, add above the bottom controls:
if viewModel.storageWarning == .warning {
    HStack {
        Image(systemName: "exclamationmark.triangle.fill")
            .foregroundStyle(.yellow)
            .accessibilityHidden(true)
        Text("Storage running low. Less than 500 MB remaining.")
            .font(.caption)
    }
    .accessibilityElement(children: .combine)
    .padding(8)
    .background(.yellow.opacity(0.15))
    .clipShape(.rect(cornerRadius: 8))
    .padding(.horizontal)
}

if viewModel.storageWarning == .critical {
    HStack {
        Image(systemName: "xmark.octagon.fill")
            .foregroundStyle(.red)
            .accessibilityHidden(true)
        Text("Storage full. Recording paused.")
            .font(.caption)
    }
    .accessibilityElement(children: .combine)
    .padding(8)
    .background(.red.opacity(0.15))
    .clipShape(.rect(cornerRadius: 8))
    .padding(.horizontal)
}
```

---

## Milestone 5 Checkpoint

- [ ] All 7 screens implemented and navigable
- [ ] Share sheet works from SessionSummary, VideoPlayer, and SavedClips
- [ ] File size confirmation shown before sharing with large-file warning
- [ ] Export to Files works via document picker
- [ ] HomeView shows last session card and storage bar
- [ ] SessionHistoryView supports swipe-to-delete and multi-select bulk delete
- [ ] Settings persist via `@AppStorage` and take effect immediately
- [ ] Auto-cleanup deletes oldest sessions when storage cap exceeded
- [ ] Storage warning banner at < 500 MB, auto-pause at < 100 MB
- [ ] Dark mode default; light mode toggle works immediately
- [ ] All touch targets ≥ 48×48 pt (56×56 on recording screen)
- [ ] `RecordingCoordinator` and `HistoryCoordinator` drive all navigation
- [ ] All ViewModels `@MainActor @Observable final class` with `Loadable<T>`
- [ ] Zero strict concurrency warnings
- [ ] History tab uses `$historyCoordinator.path` directly — no `@Bindable` inside `body`
- [ ] `ShareConfirmationView` film icon hidden from VoiceOver (decorative)
- [ ] Storage warning banners use `accessibilityElement(children: .combine)` with icons hidden
