internal import AVFoundation
import Observation

@MainActor
@Observable
final class TrimViewModel {
    private(set) var totalDurationSeconds: Double = 0
    private(set) var originalFileSizeBytes: Int64 = 0
    private(set) var isExporting = false
    private(set) var exportProgress: Double = 0
    private(set) var exportedClipId: String?
    private(set) var errorMessage: String?

    var startFraction: Double = 0
    var endFraction: Double = 1

    private let sessionId: String
    private let database: DatabaseManagerProtocol
    private let videoEditorService: VideoEditorService
    private let clipsLibraryRefreshController: ClipsLibraryRefreshController

    @ObservationIgnored private var composition: AVMutableComposition?
    @ObservationIgnored private var session: Session?
    @ObservationIgnored private var chunks: [VideoChunk] = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var exportTask: Task<Void, Never>?

    init(
        sessionId: String,
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService,
        clipsLibraryRefreshController: ClipsLibraryRefreshController
    ) {
        self.sessionId = sessionId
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

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                guard let session = try await database.fetchSession(id: sessionId) else {
                    errorMessage = "Session not found."
                    return
                }

                let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
                guard !chunks.isEmpty else {
                    errorMessage = "No video chunks available for trimming."
                    return
                }

                let urls = MediaPathResolver.resolveChunkURLs(for: chunks)
                guard !urls.isEmpty else {
                    errorMessage = "This session’s recording files are no longer available for trimming."
                    return
                }
                let composition = try await VideoCompositionBuilder.build(from: urls)
                let duration = try await composition.load(.duration)

                self.session = session
                self.chunks = chunks
                self.composition = composition
                self.totalDurationSeconds = max(CMTimeGetSeconds(duration), 0)
                self.originalFileSizeBytes = chunks.reduce(0) { $0 + $1.fileSizeBytes }
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func exportTrimmedClip() {
        guard !isExporting, let composition, let session else { return }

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
                let touchedChunks = touchedChunks(for: selectedRange)
                let clip = EditedClip(
                    id: clipId,
                    sourceSessionIds: try jsonString(from: [session.id]),
                    sourceChunkIds: try jsonString(from: touchedChunks.map(\.id)),
                    filePath: outputURL.path(),
                    clipType: "trimmed",
                    startTime: sourceDate(for: selectedRange.lowerBound),
                    endTime: sourceDate(for: selectedRange.upperBound),
                    durationSeconds: selectedDurationSeconds,
                    fileSizeBytes: fileSizeBytes,
                    codec: touchedChunks.first?.codec ?? "unknown",
                    resolution: touchedChunks.first?.resolution ?? "unknown"
                )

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

    private func touchedChunks(for selectedRange: ClosedRange<Double>) -> [VideoChunk] {
        var segmentStart: Double = 0

        return chunks.filter { chunk in
            let chunkDuration = max(chunk.endTime.timeIntervalSince(chunk.startTime), 0)
            let segmentEnd = segmentStart + chunkDuration
            defer { segmentStart = segmentEnd }

            return selectedRange.lowerBound < segmentEnd && selectedRange.upperBound > segmentStart
        }
    }

    private func sourceDate(for compositionOffsetSeconds: Double) -> Date {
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
    }
}
