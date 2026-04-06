# IMPLEMENTATION GUIDE

## BlackBox — M4: Video Playback, Trimming, and Merging

### Weeks 10–13 • ~30 Hours

---

# Before You Start

This milestone adds video playback, trimming, and merging. All ViewModels are `@MainActor @Observable final class` with `Loadable<T>` state. CPU-heavy composition building and thumbnail generation run off the main actor via `Task.detached`. Export operations show progress.

Before implementing any trim/merge persistence logic, read `files/BlackBox_M4_Metadata_Contract.md`. It defines the authoritative `EditedClip` semantics for:

- absolute source-media `startTime` / `endTime`
- authoritative `durationSeconds`
- flattened and deduplicated `sourceSessionIds` / `sourceChunkIds`
- absolute `EditedClip.filePath`
- raw-session merge support from both `SessionDetailView` and `VideoPlayerView`
- merge support for trimmed session ranges, not just whole-session or saved-clip inputs

## Prerequisites

- Milestone 3 is complete — sessions record with GPS and speed data.
- You have at least one completed session with multiple chunks on your device.

---

# Week 10: Video Player

## Task 4.1 — Build VideoPlayerRepresentable

### Features/Player/VideoPlayerRepresentable.swift

```swift
import SwiftUI
import AVKit

struct VideoPlayerRepresentable: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.showsPlaybackControls = true
        vc.allowsPictureInPicturePlayback = false
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
        if vc.player !== player { vc.player = player }
    }
}
```

## Task 4.2 — Build VideoCompositionBuilder

Stitches multiple chunk files into one seamless timeline. Runs off main actor.

### Services/VideoCompositionBuilder.swift

```swift
import AVFoundation

enum VideoCompositionBuilder {
    enum CompositionError: Error, LocalizedError {
        case cannotCreateTracks
        case noChunksProvided
        var errorDescription: String? {
            switch self {
            case .cannotCreateTracks: return "Failed to create composition tracks"
            case .noChunksProvided: return "No video chunks to play"
            }
        }
    }

    static func build(from urls: [URL]) async throws -> AVMutableComposition {
        guard !urls.isEmpty else { throw CompositionError.noChunksProvided }

        return try await Task.detached {
            let composition = AVMutableComposition()
            guard let videoTrack = composition.addMutableTrack(
                withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid
            ), let audioTrack = composition.addMutableTrack(
                withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid
            ) else { throw CompositionError.cannotCreateTracks }

            var currentTime = CMTime.zero
            for url in urls {
                let asset = AVURLAsset(url: url)
                let duration = try await asset.load(.duration)
                let timeRange = CMTimeRange(start: .zero, duration: duration)
                if let src = try await asset.loadTracks(withMediaType: .video).first {
                    try videoTrack.insertTimeRange(timeRange, of: src, at: currentTime)
                }
                if let src = try await asset.loadTracks(withMediaType: .audio).first {
                    try audioTrack.insertTimeRange(timeRange, of: src, at: currentTime)
                }
                currentTime = CMTimeAdd(currentTime, duration)
            }
            return composition
        }.value
    }
}
```

## Task 4.3 — Build VideoPlayerViewModel

`Loadable<AVPlayer>` works because `Loadable`'s `Equatable` conformance is conditional (see M1 — Loadable.swift). `AVPlayer` is not `Equatable`, so `Loadable<AVPlayer>` simply doesn't conform to `Equatable`, which is fine — the ViewModel never needs to compare player states for equality.

### Features/Player/VideoPlayerViewModel.swift

```swift
import AVFoundation

@MainActor
@Observable
final class VideoPlayerViewModel {
    private(set) var playerState: Loadable<AVPlayer> = .idle
    private var loadTask: Task<Void, Never>?

    private let sessionId: String
    private let database: DatabaseManagerProtocol

    init(sessionId: String, database: DatabaseManagerProtocol) {
        self.sessionId = sessionId
        self.database = database
    }

    func onAppear() {
        guard case .idle = playerState else { return }
        loadPlayer()
    }

    func loadPlayer() {
        loadTask?.cancel()
        playerState = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
                let urls = chunks.map { URL(fileURLWithPath: $0.filePath) }
                let composition = try await VideoCompositionBuilder.build(from: urls)
                try Task.checkCancellation()
                let player = AVPlayer(playerItem: AVPlayerItem(asset: composition))
                playerState = .loaded(player)
            } catch is CancellationError { }
            catch { playerState = .failed(error.localizedDescription) }
        }
    }

    deinit { loadTask?.cancel() }
}
```

## Task 4.4 — Build VideoPlayerView

### Features/Player/VideoPlayerView.swift

```swift
import SwiftUI
import AVKit

struct VideoPlayerView: View {
    @State private var viewModel: VideoPlayerViewModel
    let onTrim: (() -> Void)?
    let onShare: (() -> Void)?

    init(viewModel: VideoPlayerViewModel, onTrim: (() -> Void)? = nil, onShare: (() -> Void)? = nil) {
        _viewModel = State(wrappedValue: viewModel)
        self.onTrim = onTrim
        self.onShare = onShare
    }

    var body: some View {
        Group {
            switch viewModel.playerState {
            case .idle, .loading:
                ProgressView("Loading video...")
            case .loaded(let player):
                VideoPlayerRepresentable(player: player).ignoresSafeArea()
            case .failed(let message):
                ContentUnavailableView("Playback Error", systemImage: "exclamationmark.triangle",
                    description: Text(message))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 16) {
                    if let onTrim {
                        Button("Trim", systemImage: "scissors") { onTrim() }
                    }
                    if let onShare {
                        Button("Share", systemImage: "square.and.arrow.up") { onShare() }
                    }
                }
            }
        }
        .task { viewModel.onAppear() }
    }
}
```

Test: navigate from Session Summary → Player. Scrub bar should work across chunk boundaries with no visible gap at the 5-minute marks.

---

# Week 11: Trim

## Task 4.5 — Build TrimView UI

A sheet presenting a horizontal timeline with draggable start/end markers, duration info, estimated file size, and a Save Clip button.

### Features/Player/TrimView.swift

```swift
import SwiftUI

struct TrimView: View {
    @State private var viewModel: TrimViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: TrimViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                timelineSection
                infoSection
                exportButton
                Spacer()
            }
            .padding()
            .navigationTitle("Trim Clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .overlay { if viewModel.isExporting { exportingOverlay } }
            .task { await viewModel.onAppear() }
            .onChange(of: viewModel.exportedClipId) { _, newValue in
                if newValue != nil { dismiss() }
            }
        }
    }

    private var timelineSection: some View {
        VStack(spacing: 8) {
            Text("Drag the markers to select a range")
                .font(.caption).foregroundStyle(.secondary)
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color(.systemGray4)).frame(height: 40)
                    RoundedRectangle(cornerRadius: 4).fill(.blue.opacity(0.3))
                        .frame(width: CGFloat(viewModel.endFraction - viewModel.startFraction) * width, height: 40)
                        .offset(x: CGFloat(viewModel.startFraction) * width)
                    marker(color: .green)
                        .offset(x: CGFloat(viewModel.startFraction) * width - 10)
                        .gesture(DragGesture().onChanged { v in
                            viewModel.startFraction = max(0, min(v.location.x / width, viewModel.endFraction - 0.01))
                        })
                    marker(color: .red)
                        .offset(x: CGFloat(viewModel.endFraction) * width - 10)
                        .gesture(DragGesture().onChanged { v in
                            viewModel.endFraction = max(viewModel.startFraction + 0.01, min(v.location.x / width, 1.0))
                        })
                }
            }.frame(height: 40)
            HStack {
                Text(viewModel.formattedStartTime).font(.caption.monospacedDigit())
                Spacer()
                Text(viewModel.formattedEndTime).font(.caption.monospacedDigit())
            }.foregroundStyle(.secondary)
        }
    }

    private func marker(color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 20, height: 52).shadow(radius: 2)
    }

    private var infoSection: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("Duration").font(.caption).foregroundStyle(.secondary)
                Text(viewModel.formattedSelectedDuration).font(.title3.bold())
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text("Est. Size").font(.caption).foregroundStyle(.secondary)
                Text(viewModel.formattedEstimatedSize).font(.title3.bold())
            }
        }
    }

    private var exportButton: some View {
        Button {
            Task { await viewModel.exportTrimmedClip() }
        } label: {
            Text("Save Clip").font(.headline).frame(maxWidth: .infinity).padding()
                .background(.blue).foregroundStyle(.white).clipShape(.rect(cornerRadius: 12))
        }.disabled(viewModel.isExporting)
    }

    private var exportingOverlay: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView(value: viewModel.exportProgress)
                Text("Exporting clip...").foregroundStyle(.white)
            }.padding(32).background(.ultraThinMaterial).clipShape(.rect(cornerRadius: 16))
        }
    }
}
```

## Task 4.6 — Build TrimViewModel with Remux Export

Tries passthrough (fast, lossless) first, falls back to re-encode for non-keyframe boundaries.

### Features/Player/TrimViewModel.swift

```swift
import AVFoundation

@MainActor
@Observable
final class TrimViewModel {
    var startFraction: Double = 0.0
    var endFraction: Double = 1.0
    private(set) var totalDuration: Double = 0
    private(set) var isExporting = false
    private(set) var exportProgress: Double = 0
    private(set) var exportedClipId: String?

    private let sessionId: String
    private let database: DatabaseManagerProtocol
    private var composition: AVMutableComposition?
    private var exportTask: Task<Void, Never>?

    init(sessionId: String, database: DatabaseManagerProtocol) {
        self.sessionId = sessionId
        self.database = database
    }

    var startSeconds: Double { startFraction * totalDuration }
    var endSeconds: Double { endFraction * totalDuration }
    var selectedDuration: Double { endSeconds - startSeconds }
    var formattedStartTime: String { formatTime(startSeconds) }
    var formattedEndTime: String { formatTime(endSeconds) }
    var formattedSelectedDuration: String { formatTime(selectedDuration) }
    var formattedEstimatedSize: String {
        let mb = (selectedDuration / 60.0) * 4.0
        return mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : String(format: "%.0f MB", mb)
    }

    func onAppear() async {
        do {
            let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
            let urls = chunks.map { URL(fileURLWithPath: $0.filePath) }
            let comp = try await VideoCompositionBuilder.build(from: urls)
            let dur = try await comp.load(.duration)
            composition = comp
            totalDuration = CMTimeGetSeconds(dur)
        } catch { print("TrimViewModel load failed: \(error)") }
    }

    func exportTrimmedClip() async {
        guard let composition, !isExporting else { return }
        isExporting = true; exportProgress = 0

        let timeRange = CMTimeRange(
            start: CMTime(seconds: startSeconds, preferredTimescale: 600),
            end: CMTime(seconds: endSeconds, preferredTimescale: 600)
        )
        let clipsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BlackBox/clips", isDirectory: true)
        try? FileManager.default.createDirectory(at: clipsDir, withIntermediateDirectories: true)
        let clipId = UUID().uuidString
        let outputURL = clipsDir.appendingPathComponent("\(clipId).mp4")

        exportTask = Task { [weak self] in
            guard let self else { return }
            do {
                // Try passthrough first (fast, no quality loss)
                var success = await self.export(composition: composition, timeRange: timeRange,
                    outputURL: outputURL, preset: AVAssetExportPresetPassthrough)
                if !success {
                    // Fallback: re-encode (handles non-keyframe boundaries)
                    try? FileManager.default.removeItem(at: outputURL)
                    success = await self.export(composition: composition, timeRange: timeRange,
                        outputURL: outputURL, preset: AVAssetExportPresetHighestQuality)
                }
                guard success else { isExporting = false; return }
                try Task.checkCancellation()

                let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
                let fileSize = attrs[.size] as? Int64 ?? 0
                let clip = EditedClip(
                    id: clipId, sourceSessionIds: "[\"\(sessionId)\"]", sourceChunkIds: "[]",
                    filePath: outputURL.path, clipType: "trimmed",
                    startTime: Date(timeIntervalSinceReferenceDate: startSeconds),
                    endTime: Date(timeIntervalSinceReferenceDate: endSeconds),
                    durationSeconds: selectedDuration, fileSizeBytes: fileSize,
                    codec: "hevc", resolution: "1920x1080"
                )
                try await database.saveEditedClip(clip)
                exportedClipId = clipId
                isExporting = false
            } catch { print("Export failed: \(error)"); isExporting = false }
        }
    }

    private func export(composition: AVMutableComposition, timeRange: CMTimeRange,
                        outputURL: URL, preset: String) async -> Bool {
        guard let session = AVAssetExportSession(asset: composition, presetName: preset)
        else { return false }
        session.outputURL = outputURL; session.outputFileType = .mp4; session.timeRange = timeRange

        let progressTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                self.exportProgress = Double(session.progress)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        await session.export()
        progressTask.cancel(); exportProgress = 1.0
        return session.status == .completed
    }

    private func formatTime(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }

    deinit { exportTask?.cancel() }
}
```

## Task 4.7 — Test Trim Export Edge Cases

- [ ] Trim first 30 seconds → passthrough should succeed
- [ ] Trim last 30 seconds → passthrough should succeed
- [ ] Trim across a chunk boundary (4:30 – 5:30) → may need re-encode fallback
- [ ] Trim very short clip (5 seconds) → verify it plays correctly
- [ ] Trim entire session → should produce a valid copy

## Task 4.8 — Verify Trimmed Clip in Database

After exporting, verify the `EditedClip` record exists with correct `clipType`, `filePath`, `durationSeconds`, and `fileSizeBytes > 0`. Play the clip file in the system player.

---

# Week 12: Merge

## Task 4.9 — Build Merge Selection UI

Add selection state to `SavedClipsViewModel`:

```swift
// Add to SavedClipsViewModel:
var isSelectingForMerge = false
var selectedClipIds: Set<String> = []

var selectedClips: [EditedClip] {
    guard case .loaded(let all) = clips else { return [] }
    return all.filter { selectedClipIds.contains($0.id) }
}
var canMerge: Bool { selectedClipIds.count >= 2 }

func toggleSelection(clipId: String) {
    if selectedClipIds.contains(clipId) { selectedClipIds.remove(clipId) }
    else { selectedClipIds.insert(clipId) }
}

func cancelMergeSelection() {
    isSelectingForMerge = false
    selectedClipIds.removeAll()
}
```

In `SavedClipsView`, add a toolbar Merge button that enters selection mode. Each row shows a checkmark when selected. A bottom bar shows "Merge N Clips" when `canMerge`.

M4 scope clarification:

- merge is not limited to the Clips tab
- raw-session merge entry points also live in `SessionDetailView` and `VideoPlayerView`
- users can merge trimmed ranges from sessions too, not just whole sessions

## Task 4.10 — Implement Merge (Remux Path)

Uses passthrough when all inputs share codec/resolution, re-encode otherwise.

When re-encoding is required, use the highest quality available.

```swift
// Add to SavedClipsViewModel:
private(set) var isMerging = false
private(set) var mergeProgress: Double = 0
private var mergeTask: Task<Void, Never>?

func mergeSelectedClips() async {
    guard canMerge, !isMerging else { return }
    isMerging = true; mergeProgress = 0

    let toMerge = selectedClips.sorted { $0.createdAt < $1.createdAt }
    let urls = toMerge.map { URL(fileURLWithPath: $0.filePath) }
    let clipId = UUID().uuidString
    let clipsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BlackBox/clips", isDirectory: true)
    try? FileManager.default.createDirectory(at: clipsDir, withIntermediateDirectories: true)
    let outputURL = clipsDir.appendingPathComponent("\(clipId).mp4")

    mergeTask = Task { [weak self] in
        guard let self else { return }
        do {
            let composition = try await VideoCompositionBuilder.build(from: urls)
            let sameFormat = Set(toMerge.map(\.codec)).count == 1 && Set(toMerge.map(\.resolution)).count == 1
            let preset = sameFormat ? AVAssetExportPresetPassthrough : AVAssetExportPresetHighestQuality
            guard let session = AVAssetExportSession(asset: composition, presetName: preset) else {
                isMerging = false; return
            }
            session.outputURL = outputURL; session.outputFileType = .mp4
            let prog = Task { [weak self] in
                while let self, !Task.isCancelled {
                    self.mergeProgress = Double(session.progress)
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
            await session.export(); prog.cancel(); mergeProgress = 1.0
            guard session.status == .completed else { isMerging = false; return }
            try Task.checkCancellation()

            let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
            let fileSize = attrs[.size] as? Int64 ?? 0
            let totalDur = toMerge.map(\.durationSeconds).reduce(0, +)
            let clip = EditedClip(
                id: clipId, sourceSessionIds: "[]", sourceChunkIds: "[]",
                filePath: outputURL.path, clipType: "merged",
                startTime: toMerge.first?.startTime ?? Date(),
                endTime: toMerge.last?.endTime ?? Date(),
                durationSeconds: totalDur, fileSizeBytes: fileSize,
                codec: toMerge.first?.codec ?? "hevc",
                resolution: toMerge.first?.resolution ?? "1920
