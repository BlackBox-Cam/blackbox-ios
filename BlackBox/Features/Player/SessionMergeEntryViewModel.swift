import Foundation
import Observation
internal import AVFoundation

@MainActor
@Observable
final class SessionMergeEntryViewModel {
    enum MergeSelectionMode: String, CaseIterable, Identifiable {
        case wholeSession
        case trimmedRange

        var id: String { rawValue }

        var title: String {
            switch self {
            case .wholeSession:
                return "Whole drive"
            case .trimmedRange:
                return "Part of drive"
            }
        }
    }

    private(set) var loadState: Loadable<Session> = .idle
    private(set) var savedClipsState: Loadable<[EditedClip]> = .idle
    private(set) var errorMessage: String?
    private(set) var sessionDurationSeconds: Double = 0
    private(set) var chunks: [VideoChunk] = []
    private(set) var isMerging = false
    private(set) var mergeProgress: Double = 0
    private(set) var mergedClipId: String?

    var selectionMode: MergeSelectionMode = .wholeSession
    var startFraction: Double = 0
    var endFraction: Double = 1
    var selectedSavedClipIds: Set<String> = []

    private let sessionId: String
    private let database: DatabaseManagerProtocol
    private let videoEditorService: VideoEditorService
    private let clipsLibraryRefreshController: ClipsLibraryRefreshController

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var mergeTask: Task<Void, Never>?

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

    var selectedCandidate: MergeCandidate? {
        guard case .loaded(let session) = loadState else { return nil }
        guard let sessionEndTime = resolvedSessionEndTime(for: session) else { return nil }

        switch selectionMode {
        case .wholeSession:
            return .rawSessionRange(
                RawSessionMergeSelection(
                    sessionId: session.id,
                    sessionStartTime: session.startTime,
                    sessionEndTime: sessionEndTime,
                    selectedStartTime: session.startTime,
                    selectedEndTime: sessionEndTime,
                    sourceChunkIds: chunks.map(\.id),
                    codec: chunks.first?.codec ?? "unknown",
                    resolution: chunks.first?.resolution ?? "unknown"
                )
            )
        case .trimmedRange:
            let selectedStart = sourceDate(for: selectedStartSeconds)
            let selectedEnd = sourceDate(for: selectedEndSeconds)
            return .rawSessionRange(
                RawSessionMergeSelection(
                    sessionId: session.id,
                    sessionStartTime: session.startTime,
                    sessionEndTime: sessionEndTime,
                    selectedStartTime: selectedStart,
                    selectedEndTime: selectedEnd,
                    sourceChunkIds: touchedChunks(in: selectedStart...selectedEnd).map(\.id),
                    codec: chunks.first?.codec ?? "unknown",
                    resolution: chunks.first?.resolution ?? "unknown"
                )
            )
        }
    }

    var selectedSavedClips: [EditedClip] {
        guard case .loaded(let clips) = savedClipsState else { return [] }
        return clips.filter { selectedSavedClipIds.contains($0.id) }
    }

    var mergeCandidates: [MergeCandidate] {
        let savedClipCandidates = selectedSavedClips.map { MergeCandidate.editedClip($0) }
        guard let selectedCandidate else { return savedClipCandidates }
        return [selectedCandidate] + savedClipCandidates
    }

    var canExecuteMerge: Bool {
        !mergeCandidates.isEmpty && !isMerging
    }

    var selectedStartSeconds: Double {
        sessionDurationSeconds * startFraction
    }

    var selectedEndSeconds: Double {
        sessionDurationSeconds * endFraction
    }

    var formattedStartTime: String {
        format(seconds: selectedStartSeconds)
    }

    var formattedEndTime: String {
        format(seconds: selectedEndSeconds)
    }

    var formattedSelectedDuration: String {
        format(seconds: max(selectedEndSeconds - selectedStartSeconds, 0))
    }

    var selectedCandidateSummary: String {
        guard let selectedCandidate else { return "Nothing to merge yet" }
        return "\(selectedCandidate.candidateKindTitle) · \(formattedSelectedDuration)"
    }

    var formattedMergeProgress: String {
        mergeProgress.formatted(.percent.precision(.fractionLength(0)))
    }

    func onAppear() {
        guard case .idle = loadState else { return }

        loadState = .loading
        savedClipsState = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                guard let session = try await database.fetchSession(id: sessionId) else {
                    loadState = .failed("Session not found")
                    return
                }

                let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
                guard !chunks.isEmpty else {
                    loadState = .failed("No chunks available for merge")
                    return
                }

                self.chunks = chunks.sorted { $0.startTime < $1.startTime }
                self.sessionDurationSeconds = max(totalDuration(from: self.chunks), 0)
                let savedClips = try await database.fetchAllClips()
                loadState = .loaded(session)
                savedClipsState = .loaded(savedClips)
            } catch is CancellationError {
                return
            } catch {
                loadState = .failed(error.localizedDescription)
                savedClipsState = .failed(error.localizedDescription)
                errorMessage = error.localizedDescription
            }
        }
    }

    func toggleSavedClipSelection(_ clipId: String) {
        if selectedSavedClipIds.contains(clipId) {
            selectedSavedClipIds.remove(clipId)
        } else {
            selectedSavedClipIds.insert(clipId)
        }
    }

    func executeMerge() {
        guard canExecuteMerge else { return }

        isMerging = true
        mergeProgress = 0
        errorMessage = nil
        mergeTask?.cancel()

        mergeTask = Task { [weak self] in
            guard let self else { return }

            let mergeCandidates = self.mergeCandidates
            let mergedClipId = UUID().uuidString
            var resolvedInputs: [ResolvedMergeInput] = []

            do {
                resolvedInputs = try await resolveInputs(for: mergeCandidates)
                let inputURLs = resolvedInputs.flatMap(\.inputURLs)
                let requiresReencode = Set(mergeCandidates.map(\.codec)).count > 1 || Set(mergeCandidates.map(\.resolution)).count > 1

                let outputURL = try await videoEditorService.exportMergedClip(
                    inputURLs: inputURLs,
                    clipId: mergedClipId,
                    requiresReencode: requiresReencode,
                    progressHandler: { [weak self] progress in
                        await MainActor.run {
                            self?.mergeProgress = progress
                        }
                    }
                )
                let outputMetadata = try await videoEditorService.exportedVideoMetadata(at: outputURL)

                let mergedClip = EditedClip(
                    id: mergedClipId,
                    sourceSessionIds: try jsonString(from: mergeCandidates.flatMap(\.sourceSessionIds)),
                    sourceChunkIds: try jsonString(from: mergeCandidates.flatMap(\.sourceChunkIds)),
                    filePath: outputURL.path(),
                    clipType: "merged",
                    startTime: mergeCandidates.map(\.startTime).min() ?? .now,
                    endTime: mergeCandidates.map(\.endTime).max() ?? .now,
                    durationSeconds: mergeCandidates.reduce(0) { $0 + $1.durationSeconds },
                    fileSizeBytes: try fileSize(at: outputURL),
                    codec: outputMetadata.codec,
                    resolution: outputMetadata.resolution
                )

                try await database.saveEditedClip(mergedClip)
                try? removeTemporaryInputs(resolvedInputs)
                clipsLibraryRefreshController.invalidate()

                self.mergedClipId = mergedClipId
                self.mergeProgress = 1
            } catch is CancellationError {
                try? removeTemporaryInputs(resolvedInputs)
                return
            } catch {
                try? removeTemporaryInputs(resolvedInputs)
                errorMessage = error.localizedDescription
            }

            isMerging = false
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    private func totalDuration(from chunks: [VideoChunk]) -> Double {
        chunks.reduce(0) { partialResult, chunk in
            partialResult + max(chunk.endTime.timeIntervalSince(chunk.startTime), 0)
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

        return chunks.last?.endTime ?? .now
    }

    private func touchedChunks(in selectedRange: ClosedRange<Date>) -> [VideoChunk] {
        chunks.filter { chunk in
            selectedRange.lowerBound < chunk.endTime && selectedRange.upperBound > chunk.startTime
        }
    }

    private func resolvedSessionEndTime(for session: Session) -> Date? {
        session.endTime ?? chunks.last?.endTime
    }

    private func format(seconds: Double) -> String {
        let totalSeconds = max(Int(seconds.rounded(.down)), 0)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let remainingSeconds = totalSeconds % 60

        if hours > 0 {
            return "\(hours):\(twoDigits(minutes)):\(twoDigits(remainingSeconds))"
        }

        return "\(minutes):\(twoDigits(remainingSeconds))"
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }

    private func resolveInputs(for candidates: [MergeCandidate]) async throws -> [ResolvedMergeInput] {
        var resolvedInputs: [ResolvedMergeInput] = []

        for candidate in candidates {
            switch candidate {
            case .editedClip(let clip):
                guard let clipURL = MediaPathResolver.resolveClipURL(for: clip) else {
                    throw MergeResolutionError.missingClipFile
                }

                resolvedInputs.append(
                    ResolvedMergeInput(
                        inputURLs: [clipURL],
                        temporaryURLs: []
                    )
                )
            case .rawSessionRange(let selection):
                let sessionChunks = chunks.filter { selection.sourceChunkIds.contains($0.id) }
                let resolvedChunkURLs = try resolveChunkURLs(for: sessionChunks)
                if selection.isWholeSession {
                    resolvedInputs.append(
                        ResolvedMergeInput(
                            inputURLs: resolvedChunkURLs,
                            temporaryURLs: []
                        )
                    )
                    continue
                }

                let composition = try await VideoCompositionBuilder.build(from: resolvedChunkURLs)
                let startOffset = max(selection.selectedStartTime.timeIntervalSince(selection.sessionStartTime), 0)
                let timeRange = CMTimeRange(
                    start: CMTime(seconds: startOffset, preferredTimescale: 600),
                    duration: CMTime(seconds: selection.durationSeconds, preferredTimescale: 600)
                )
                let tempClipId = UUID().uuidString
                let tempURL = try await videoEditorService.exportTrimmedClip(
                    composition: composition,
                    timeRange: timeRange,
                    clipId: tempClipId,
                    progressHandler: { [weak self] progress in
                        await MainActor.run {
                            self?.mergeProgress = min(progress * 0.5, 0.5)
                        }
                    }
                )

                resolvedInputs.append(
                    ResolvedMergeInput(
                        inputURLs: [tempURL],
                        temporaryURLs: [tempURL]
                    )
                )
            }
        }

        return resolvedInputs
    }

    private func resolveChunkURLs(for chunks: [VideoChunk]) throws -> [URL] {
        let resolvedURLs = MediaPathResolver.resolveChunkURLs(for: chunks)
        guard !resolvedURLs.isEmpty else {
            throw MergeResolutionError.missingSessionFiles
        }
        return resolvedURLs
    }

    private func removeTemporaryInputs(_ resolvedInputs: [ResolvedMergeInput]) throws {
        let fileManager = FileManager.default
        for url in resolvedInputs.flatMap(\.temporaryURLs) {
            guard fileManager.fileExists(atPath: url.path) else { continue }
            try fileManager.removeItem(at: url)
        }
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
        mergeTask?.cancel()
    }
}

private struct ResolvedMergeInput: Sendable {
    let inputURLs: [URL]
    let temporaryURLs: [URL]
}

private enum MergeResolutionError: LocalizedError {
    case missingSessionFiles
    case missingClipFile

    var errorDescription: String? {
        switch self {
        case .missingSessionFiles:
            return "This session’s recording files are no longer available for merging."
        case .missingClipFile:
            return "One of the selected saved clips is no longer available."
        }
    }
}
