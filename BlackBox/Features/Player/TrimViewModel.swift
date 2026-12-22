internal import AVFoundation
import Observation
import UIKit

@MainActor
@Observable
final class TrimViewModel {
    private(set) var totalDurationSeconds: Double = 0
    private(set) var originalFileSizeBytes: Int64 = 0
    private(set) var isExporting = false
    private(set) var exportProgress: Double = 0
    private(set) var exportedClipId: String?
    private(set) var errorMessage: String?
    /// Plays the footage above the strip; shows the frame at a handle while it's dragged.
    private(set) var previewPlayer: AVPlayer?
    private(set) var isPreviewPlaying = false
    /// Frames spread across the drive, drawn under the trim handles.
    private(set) var filmstripFrames: [UIImage] = []

    static let filmstripFrameCount = 8

    var startFraction: Double = 0
    var endFraction: Double = 1

    private let source: TrimSource
    private let role: TripVideoRole
    private let database: DatabaseManagerProtocol
    private let videoEditorService: VideoEditorService
    private let clipsLibraryRefreshController: ClipsLibraryRefreshController

    @ObservationIgnored private var composition: AVMutableComposition?
    @ObservationIgnored private var session: Session?
    /// The clip being trimmed, when trimming a clip rather than a drive.
    @ObservationIgnored private var sourceClip: EditedClip?
    @ObservationIgnored private var chunks: [VideoChunk] = []
    @ObservationIgnored private var timeline: PlaybackTimeline?
    @ObservationIgnored private var combinedSpans: [TripVideoOutput.RecordedSpan]?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    @ObservationIgnored private var filmstripTask: Task<Void, Never>?
    @ObservationIgnored private var selectionEndObserver: Any?

    init(
        sessionId: String,
        role: TripVideoRole = .single,
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService,
        clipsLibraryRefreshController: ClipsLibraryRefreshController
    ) {
        source = .session(sessionId)
        self.role = role
        self.database = database
        self.videoEditorService = videoEditorService
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
    }

    /// Trims a saved clip into a new clip; the clip itself is kept as it is.
    init(
        clipId: String,
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService,
        clipsLibraryRefreshController: ClipsLibraryRefreshController
    ) {
        source = .clip(clipId)
        role = .single
        self.database = database
        self.videoEditorService = videoEditorService
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
    }

    var selectedStartSeconds: Double {
        totalDurationSeconds * startFraction
    }

    var selectedEndSeconds: Double {
        totalDurationSeconds * endFraction
    }

    var selectedDurationSeconds: Double {
        max(0, selectedEndSeconds - selectedStartSeconds)
    }

    var formattedStartTime: String {
        formatTime(selectedStartSeconds)
    }

    var formattedEndTime: String {
        formatTime(selectedEndSeconds)
    }

    var formattedSelectedDuration: String {
        formatTime(selectedDurationSeconds)
    }

    var formattedEstimatedSize: String {
        estimatedFileSizeBytes.formatted(.byteCount(style: .file))
    }

    var formattedExportProgress: String {
        exportProgress.formatted(.percent.precision(.fractionLength(0)))
    }

    private var estimatedFileSizeBytes: Int64 {
        guard totalDurationSeconds > 0 else { return 0 }
        let ratio = selectedDurationSeconds / totalDurationSeconds
        return Int64(Double(originalFileSizeBytes) * ratio)
    }

    func onAppear() {
        guard loadTask == nil else { return }

        if case .clip(let clipId) = source {
            loadClip(id: clipId)
            return
        }
        guard case .session(let sessionId) = source else { return }

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                guard let session = try await database.fetchSession(id: sessionId) else {
                    errorMessage = "Session not found."
                    return
                }

                let available = try await database.fetchVideoChunks(sessionId: sessionId, role: role == .combined ? nil : role)
                let urls: [URL]
                if role == .combined {
                    let outputs = try await database.fetchTripVideoOutputs(sessionID: sessionId)
                    guard let output = outputs.first(where: { $0.role == .combined }),
                          let url = MediaPathResolver.resolveTripVideoOutputURL(for: output) else {
                        errorMessage = "The combined video is unavailable for trimming."
                        return
                    }
                    urls = [url]
                    combinedSpans = output.recordedSpans
                    if let spans = combinedSpans {
                        timeline = PlaybackTimeline(ranges: spans.map(\.range))
                    }
                    chunks = available
                    originalFileSizeBytes = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                } else {
                    let resolved = available.compactMap { chunk in
                        MediaPathResolver.resolveChunkURL(for: chunk).map { (chunk, $0) }
                    }
                    urls = resolved.map { $0.1 }
                    chunks = resolved.map { $0.0 }
                    originalFileSizeBytes = chunks.reduce(0) { $0 + $1.fileSizeBytes }
                }
                guard !urls.isEmpty else {
                    errorMessage = "This session’s recording files are no longer available for trimming."
                    return
                }
                let result = try await VideoCompositionBuilder.buildWithDurations(from: urls)
                let composition = result.composition
                let duration = try await composition.load(.duration)
                if role == .rear || role == .front {
                    for (index, duration) in result.durations.enumerated() {
                        chunks[index].playableDuration = duration
                    }
                    timeline = PlaybackTimeline(chunks: chunks, role: role)
                }

                self.session = session
                self.composition = composition
                self.totalDurationSeconds = max(CMTimeGetSeconds(duration), 0)
                // The preview gets its own copy so it never shares a mutable asset with export.
                if let previewAsset = composition.copy() as? AVComposition {
                    self.previewPlayer = AVPlayer(playerItem: AVPlayerItem(asset: previewAsset))
                }
                loadFilmstrip(from: urls)
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func loadClip(id clipId: String) {
        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                guard let clip = try await database.fetchEditedClip(id: clipId) else {
                    errorMessage = "Clip not found."
                    return
                }

                guard let url = MediaPathResolver.resolveClipURL(for: clip) else {
                    errorMessage = "This clip’s file is no longer on this phone."
                    return
                }

                let composition = try await VideoCompositionBuilder.build(from: [url])
                let duration = try await composition.load(.duration)

                self.sourceClip = clip
                self.composition = composition
                self.totalDurationSeconds = max(CMTimeGetSeconds(duration), 0)
                self.originalFileSizeBytes = clip.fileSizeBytes
                if let previewAsset = composition.copy() as? AVComposition {
                    self.previewPlayer = AVPlayer(playerItem: AVPlayerItem(asset: previewAsset))
                }
                loadFilmstrip(from: [url])
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Preview

    /// Plays from the start handle and stops at the end handle.
    func togglePreviewPlayback() {
        guard let previewPlayer else { return }

        if isPreviewPlaying {
            stopPreview()
            return
        }

        removeSelectionEndObserver()
        let endTime = CMTime(seconds: selectedEndSeconds, preferredTimescale: 600)
        selectionEndObserver = previewPlayer.addBoundaryTimeObserver(
            forTimes: [NSValue(time: endTime)],
            queue: .main
        ) { [weak self] in
            MainActor.assumeIsolated {
                self?.stopPreview()
            }
        }

        previewPlayer.seek(
            to: CMTime(seconds: selectedStartSeconds, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self] finished in
            guard finished else { return }
            Task { @MainActor in
                guard let self, self.isPreviewPlaying else { return }
                self.previewPlayer?.play()
            }
        }
        isPreviewPlaying = true
    }

    /// Shows the frame at a handle while it moves.
    func showPreviewFrame(atFraction fraction: Double) {
        guard let previewPlayer else { return }
        if isPreviewPlaying {
            stopPreview()
        }
        previewPlayer.seek(
            to: CMTime(seconds: totalDurationSeconds * min(max(fraction, 0), 1), preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    func stopPreview() {
        previewPlayer?.pause()
        isPreviewPlaying = false
        removeSelectionEndObserver()
    }

    private func removeSelectionEndObserver() {
        if let selectionEndObserver {
            previewPlayer?.removeTimeObserver(selectionEndObserver)
        }
        selectionEndObserver = nil
    }

    private func loadFilmstrip(from urls: [URL]) {
        filmstripTask?.cancel()
        filmstripTask = Task { [weak self] in
            let frames = (try? await VideoFrameGenerator.filmstrip(
                from: urls,
                count: Self.filmstripFrameCount
            )) ?? []
            guard !Task.isCancelled else { return }
            self?.filmstripFrames = frames
        }
    }

    func exportTrimmedClip() {
        guard !isExporting, let composition, session != nil || sourceClip != nil else { return }
        stopPreview()

        let selectedRange = selectedStartSeconds...selectedEndSeconds
        let timeRange = CMTimeRange(
            start: CMTime(seconds: selectedRange.lowerBound, preferredTimescale: 600),
            duration: CMTime(seconds: selectedDurationSeconds, preferredTimescale: 600)
        )

        isExporting = true
        exportProgress = 0
        errorMessage = nil

        exportTask?.cancel()
        exportTask = Task { [weak self] in
            guard let self else { return }

            let clipId = UUID().uuidString

            do {
                let outputURL = try await videoEditorService.exportTrimmedClip(
                    composition: composition,
                    timeRange: timeRange,
                    clipId: clipId,
                    progressHandler: { [weak self] progress in
                        await MainActor.run {
                            self?.exportProgress = progress
                        }
                    }
                )

                let fileSizeBytes = try fileSize(at: outputURL)
                let clip: EditedClip
                if let sourceClip {
                    clip = trimmedClip(
                        of: sourceClip,
                        id: clipId,
                        outputURL: outputURL,
                        range: selectedRange,
                        fileSizeBytes: fileSizeBytes
                    )
                } else if let session {
                    let touchedChunks = touchedChunks(for: selectedRange)
                    let sourceIDs = combinedSpans != nil ? touchedCombinedIDs(for: selectedRange) : touchedChunks.map(\.id)
                    let metadata = role == .combined ? try await videoEditorService.exportedVideoMetadata(at: outputURL) : nil
                    clip = EditedClip(
                        id: clipId,
                        sourceSessionIds: try jsonString(from: [session.id]),
                        sourceChunkIds: try jsonString(from: sourceIDs),
                        filePath: outputURL.path(),
                        clipType: "trimmed",
                        startTime: sourceDate(for: selectedRange.lowerBound),
                        endTime: sourceDate(for: selectedRange.upperBound),
                        durationSeconds: selectedDurationSeconds,
                        fileSizeBytes: fileSizeBytes,
                        codec: metadata?.codec ?? touchedChunks.first?.codec ?? "unknown",
                        resolution: metadata?.resolution ?? touchedChunks.first?.resolution ?? "unknown"
                    )
                } else {
                    isExporting = false
                    return
                }

                try await database.saveEditedClip(clip)
                clipsLibraryRefreshController.invalidate()
                exportedClipId = clipId
                exportProgress = 1
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }

            isExporting = false
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    /// A shorter copy of a saved clip, always tagged "trimmed". A cut of a merged clip keeps the
    /// merged clip's overall start and end: its footage still joins separate stretches, so
    /// where in real time each frame was recorded isn't known, and the player can tell that
    /// from the span not matching the length.
    private func trimmedClip(
        of source: EditedClip,
        id: String,
        outputURL: URL,
        range: ClosedRange<Double>,
        fileSizeBytes: Int64
    ) -> EditedClip {
        let isMerged = source.clipType == "merged"
        return EditedClip(
            id: id,
            sourceSessionIds: source.sourceSessionIds,
            sourceChunkIds: source.sourceChunkIds,
            filePath: outputURL.path(),
            clipType: "trimmed",
            startTime: isMerged ? source.startTime : source.startTime.addingTimeInterval(range.lowerBound),
            endTime: isMerged ? source.endTime : source.startTime.addingTimeInterval(range.upperBound),
            durationSeconds: selectedDurationSeconds,
            fileSizeBytes: fileSizeBytes,
            codec: source.codec,
            resolution: source.resolution
        )
    }

    private func touchedChunks(for selectedRange: ClosedRange<Double>) -> [VideoChunk] {
        var segmentStart: Double = 0

        return chunks.filter { chunk in
            let chunkDuration = chunk.playableDuration ?? max(chunk.endTime.timeIntervalSince(chunk.startTime), 0)
            let segmentEnd = segmentStart + chunkDuration
            defer { segmentStart = segmentEnd }

            return selectedRange.lowerBound < segmentEnd && selectedRange.upperBound > segmentStart
        }
    }

    private func touchedCombinedIDs(for range: ClosedRange<Double>) -> [String] {
        guard let spans = combinedSpans, let timeline else { return [] }
        var seen: Set<String> = []
        return spans.flatMap { span -> [String] in
            guard let start = timeline.playbackSeconds(atRecordedDate: span.start, playbackDuration: totalDurationSeconds),
                  range.upperBound > start else { return [] }
            let length = span.end.timeIntervalSince(span.start) * totalDurationSeconds / max(timeline.recordedDuration, 0.001)
            guard range.lowerBound < start + length else { return [] }
            return span.chunkIDs.filter { seen.insert($0).inserted }
        }
    }

    private func sourceDate(for compositionOffsetSeconds: Double) -> Date {
        if let recorded = timeline?.recordedDate(atPlaybackSeconds: compositionOffsetSeconds, playbackDuration: totalDurationSeconds) {
            return recorded
        }
        var remainingOffset = max(compositionOffsetSeconds, 0)

        for chunk in chunks {
            let chunkDuration = max(chunk.endTime.timeIntervalSince(chunk.startTime), 0)
            if remainingOffset <= chunkDuration {
                return chunk.startTime.addingTimeInterval(remainingOffset)
            }
            remainingOffset -= chunkDuration
        }

        return chunks.last?.endTime ?? session?.startTime ?? .now
    }

    private func formatTime(_ seconds: Double) -> String {
        let totalSeconds = max(Int(seconds.rounded(.down)), 0)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let remainingSeconds = totalSeconds % 60

        if hours > 0 {
            return "\(twoDigits(hours)):\(twoDigits(minutes)):\(twoDigits(remainingSeconds))"
        }

        return "\(twoDigits(minutes)):\(twoDigits(remainingSeconds))"
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }

    private func jsonString(from values: [String]) throws -> String {
        let data = try JSONEncoder().encode(Array(Set(values)).sorted())
        return String(decoding: data, as: UTF8.self)
    }

    private func fileSize(at url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values.fileSize ?? 0)
    }

    deinit {
        loadTask?.cancel()
        exportTask?.cancel()
        filmstripTask?.cancel()
    }
}

private enum TrimSource {
    case session(String)
    case clip(String)
}
