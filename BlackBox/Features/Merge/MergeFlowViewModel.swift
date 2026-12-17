import Foundation
import Observation
import UIKit

/// The merge flow: choose drives and clips in order, review and trim them, then join them
/// into a new clip. The originals are never changed.
@MainActor
@Observable
final class MergeFlowViewModel {
    private(set) var sources: Loadable<[MergeSource]> = .idle
    var filter: MergeSourceFilter = .all
    /// Chosen source ids, in the order they were tapped.
    private(set) var selectedIds: [String] = []
    /// The parts on Review, in merge order; built from `selectedIds`.
    private(set) var parts: [MergePart] = []
    private(set) var isPreparingReview = false
    var path: [MergeFlowStep] = []
    /// The part open on Trim part.
    var trimmingPart: MergePartTrimViewModel?

    private(set) var phase: MergeFlowPhase = .editing
    private(set) var mergeProgress: Double = 0
    private(set) var secondsLeft: Double?
    private(set) var errorTitle = "Couldn't merge"
    private(set) var errorMessage: String?

    let preview = MergeReviewPreview()

    private let preselectedSessionId: String?
    private let database: DatabaseManagerProtocol
    private let videoEditorService: VideoEditorService
    private let thumbnailStore: ThumbnailStore
    private let clipsLibraryRefreshController: ClipsLibraryRefreshController

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var prepareTask: Task<Void, Never>?
    @ObservationIgnored private var mergeTask: Task<Void, Never>?
    @ObservationIgnored private var mergeStartedAt: Date?

    init(
        preselectedSessionId: String?,
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService,
        thumbnailStore: ThumbnailStore,
        clipsLibraryRefreshController: ClipsLibraryRefreshController
    ) {
        self.preselectedSessionId = preselectedSessionId
        self.database = database
        self.videoEditorService = videoEditorService
        self.thumbnailStore = thumbnailStore
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
    }

    // MARK: - Choose

    func onAppear() {
        guard case .idle = sources else { return }
        sources = .loading

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let sessions = try await database.fetchAllSessions()
                let clips = try await database.fetchAllClips()
                // A drive still recording can't be merged yet.
                let drives = sessions
                    .filter { $0.endTime != nil && $0.status != "active" && $0.status != "paused" }
                    .map(MergeSource.init(session:))
                let all = (drives + clips.map(MergeSource.init(clip:)))
                    .sorted { $0.recordedStart > $1.recordedStart }
                sources = .loaded(all)

                if let preselectedSessionId,
                   let drive = all.first(where: { $0.kind == .drive && $0.recordId == preselectedSessionId }),
                   selectedIds.isEmpty {
                    selectedIds = [drive.id]
                }
            } catch is CancellationError {
                return
            } catch {
                sources = .failed(error.localizedDescription)
            }
        }
    }

    var filteredSources: [MergeSource] {
        guard case .loaded(let all) = sources else { return [] }
        return all.filter { filter.includes($0) }
    }

    var hasNoSources: Bool {
        guard case .loaded(let all) = sources else { return false }
        return all.isEmpty
    }

    /// 1-based position in the merge, or `nil` when not chosen.
    func selectionOrder(of source: MergeSource) -> Int? {
        selectedIds.firstIndex(of: source.id).map { $0 + 1 }
    }

    func toggleSelection(_ source: MergeSource) {
        if let index = selectedIds.firstIndex(of: source.id) {
            selectedIds.remove(at: index)
        } else {
            selectedIds.append(source.id)
        }
    }

    /// "Clip · 1:24 · 11 MB"
    func subtitle(for source: MergeSource) -> String {
        "\(source.kindTitle) · \(DisplayFormatting.playbackTime(source.listedDurationSeconds)) · \(DisplayFormatting.fileSize(source.fileSizeBytes))"
    }

    var canReview: Bool {
        selectedIds.count >= 2 && !isPreparingReview
    }

    /// "3 selected" or "None selected"
    var selectionCountLabel: String {
        selectedIds.isEmpty ? "None selected" : "\(selectedIds.count.formatted(.number)) selected"
    }

    /// "4:18 total · about 38 MB", or why Review is off.
    var selectionTotalLabel: String {
        guard selectedIds.count >= 2 else { return "Pick at least 2 to merge" }
        let chosen = selectedSources
        let seconds = chosen.reduce(0) { $0 + $1.listedDurationSeconds }
        let bytes = chosen.reduce(Int64(0)) { $0 + $1.fileSizeBytes }
        return "\(DisplayFormatting.playbackTime(seconds)) total · about \(DisplayFormatting.fileSize(bytes))"
    }

    func thumbnail(for source: MergeSource) -> UIImage? {
        switch source.kind {
        case .drive:
            thumbnailStore.thumbnail(forSession: source.recordId)
        case .clip:
            clipFileURL(for: source).flatMap { thumbnailStore.thumbnail(for: .file($0)) }
        }
    }

    func loadThumbnail(for source: MergeSource) async {
        switch source.kind {
        case .drive:
            await thumbnailStore.loadThumbnail(forSession: source.recordId)
        case .clip:
            guard let url = clipFileURL(for: source) else { return }
            await thumbnailStore.loadThumbnail(for: .file(url))
        }
    }

    /// Measures the chosen files, keeps any trims already made, then opens Review.
    func goToReview() {
        guard canReview else { return }
        isPreparingReview = true
        prepareTask?.cancel()

        let chosen = selectedSources
        let existingParts = Dictionary(uniqueKeysWithValues: parts.map { ($0.id, $0) })

        prepareTask = Task { [weak self] in
            guard let self else { return }
            defer { isPreparingReview = false }

            do {
                var newParts: [MergePart] = []
                for source in chosen {
                    if let existing = existingParts[source.id] {
                        newParts.append(existing)
                    } else {
                        let media = try await MergeMediaResolver.resolve(source, database: database)
                        newParts.append(MergePart(source: source, media: media))
                    }
                }
                try Task.checkCancellation()
                setParts(newParts)
                path = [.review]
            } catch is CancellationError {
                return
            } catch {
                presentError(title: "Couldn't open these videos", message: error.localizedDescription)
            }
        }
    }

    private var selectedSources: [MergeSource] {
        guard case .loaded(let all) = sources else { return [] }
        let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        return selectedIds.compactMap { byId[$0] }
    }

    private func clipFileURL(for source: MergeSource) -> URL? {
        source.clipFilePath.flatMap { MediaPathResolver.resolveClipURL(from: URL(fileURLWithPath: $0)) }
    }

    // MARK: - Review

    var totalKeptSeconds: Double {
        parts.reduce(0) { $0 + $1.keptDurationSeconds }
    }

    var formattedTotalKept: String {
        DisplayFormatting.playbackTime(totalKeptSeconds)
    }

    var estimatedBytes: Int64 {
        parts.reduce(0) { $0 + $1.estimatedBytes }
    }

    /// Parts recorded in different formats are converted to one so they can be joined.
    var requiresReencode: Bool {
        Set(parts.flatMap(\.media.formats)).count > 1
    }

    var reviewNote: String {
        let size = "About \(DisplayFormatting.fileSize(estimatedBytes))."
        if requiresReencode {
            return "\(size) Some parts are converted to match, and the originals stay as they are."
        }
        return "\(size) No quality is lost, and the originals stay as they are."
    }

    var canMerge: Bool {
        parts.count >= 2 && phase == .editing
    }

    /// "Merge 3 parts"
    var mergeButtonTitle: String {
        "Merge \(parts.count.formatted(.number)) parts"
    }

    /// "1:24 · 11 MB" or "Trimmed to 1:30 of 2:16"
    func detail(for part: MergePart) -> String {
        if part.isTrimmed {
            return "Trimmed to \(DisplayFormatting.playbackTime(part.keptDurationSeconds)) of \(DisplayFormatting.playbackTime(part.fullDurationSeconds))"
        }
        return "\(DisplayFormatting.playbackTime(part.fullDurationSeconds)) · \(DisplayFormatting.fileSize(part.media.totalBytes))"
    }

    /// Each part's share of the merged length, for the timeline widths.
    var partFractions: [Double] {
        let total = totalKeptSeconds
        guard total > 0 else { return parts.map { _ in 0 } }
        return parts.map { $0.keptDurationSeconds / total }
    }

    /// Index of the part playing in the preview.
    var currentPartIndex: Int {
        var end: Double = 0
        for (index, part) in parts.enumerated() {
            end += part.keptDurationSeconds
            if preview.currentSeconds < end { return index }
        }
        return max(parts.count - 1, 0)
    }

    /// "Part 2 of 3 · 15 Dec, 18:31" over the preview.
    var previewBadge: String? {
        guard parts.indices.contains(currentPartIndex) else { return nil }
        let part = parts[currentPartIndex]
        return "Part \((currentPartIndex + 1).formatted(.number)) of \(parts.count.formatted(.number)) · \(part.source.title)"
    }

    var formattedPreviewPosition: String {
        DisplayFormatting.playbackTime(preview.currentSeconds)
    }

    func movePart(from source: Int, to destination: Int) {
        guard parts.indices.contains(source) else { return }
        let target = min(max(destination, 0), parts.count - 1)
        guard target != source else { return }
        var reordered = parts
        let part = reordered.remove(at: source)
        reordered.insert(part, at: target)
        setParts(reordered)
    }

    func removePart(_ part: MergePart) {
        setParts(parts.filter { $0.id != part.id })
    }

    func beginTrimming(_ part: MergePart) {
        guard let index = parts.firstIndex(where: { $0.id == part.id }) else { return }
        preview.pause()
        trimmingPart = MergePartTrimViewModel(part: part, partNumber: index + 1, partCount: parts.count)
    }

    /// Keeps `start...end` seconds of the part.
    func applyTrim(partId: String, start: Double, end: Double) {
        guard let index = parts.firstIndex(where: { $0.id == partId }) else { return }
        var updated = parts
        let full = updated[index].fullDurationSeconds
        updated[index].trimStart = min(max(start, 0), full)
        updated[index].trimEnd = min(max(end, updated[index].trimStart), full)
        setParts(updated)
        trimmingPart = nil
    }

    func resetTrim(partId: String) {
        guard let part = parts.first(where: { $0.id == partId }) else { return }
        applyTrim(partId: partId, start: 0, end: part.fullDurationSeconds)
    }

    func leaveReview() {
        preview.stop()
    }

    /// Keeps the chosen list in the Review order, so going back shows the same numbers.
    private func setParts(_ newParts: [MergePart]) {
        parts = newParts
        selectedIds = newParts.map(\.id)
        preview.load(segments: newParts.flatMap(\.segments))
    }

    // MARK: - Merge

    /// "Merging 3 parts" or "Merge complete"
    var progressHeading: String {
        if case .finished = phase { return "Merge complete" }
        return "Merging \(parts.count.formatted(.number)) parts"
    }

    /// "About 12 seconds left" or "Saved to Clips · 3:52"
    var progressDetail: String {
        if case .finished(_, let summary) = phase {
            return "Saved to Clips · \(DisplayFormatting.playbackTime(summary.totalDurationSeconds))"
        }
        guard let secondsLeft else { return "Getting ready…" }
        if secondsLeft < 60 {
            let seconds = max(Int(secondsLeft.rounded()), 1)
            return "About \(seconds.formatted(.number)) \(seconds == 1 ? "second" : "seconds") left"
        }
        let minutes = Int((secondsLeft / 60).rounded())
        return "About \(minutes.formatted(.number)) min left"
    }

    /// "14 Dec, 07:55 (trimmed)"
    func progressLabel(for part: MergePart) -> String {
        part.isTrimmed ? "\(part.source.title) (trimmed)" : part.source.title
    }

    /// A part counts as done once the export has passed its end.
    func isPartMerged(at index: Int) -> Bool {
        if case .finished = phase { return true }
        let total = totalKeptSeconds
        guard total > 0, parts.indices.contains(index) else { return false }
        let end = parts[...index].reduce(0) { $0 + $1.keptDurationSeconds }
        return mergeProgress >= end / total - 0.001
    }

    func startMerge() {
        guard canMerge else { return }
        preview.pause()

        let partsToMerge = parts
        let segments = partsToMerge.flatMap(\.segments)
        let needsReencode = requiresReencode
        let clipId = UUID().uuidString

        phase = .merging
        mergeProgress = 0
        secondsLeft = nil
        mergeStartedAt = .now
        dismissError()

        mergeTask?.cancel()
        mergeTask = Task { [weak self] in
            guard let self else { return }
            var writtenURL: URL?

            do {
                let composition = try await MergeCompositionBuilder.build(from: segments)
                let outputURL = try await videoEditorService.exportComposition(
                    composition,
                    clipId: clipId,
                    requiresReencode: needsReencode,
                    progressHandler: { [weak self] progress in
                        await MainActor.run {
                            self?.updateProgress(progress)
                        }
                    }
                )
                writtenURL = outputURL
                try Task.checkCancellation()

                let metadata = try await videoEditorService.exportedVideoMetadata(at: outputURL)
                let summary = Self.summary(of: partsToMerge)
                let clip = EditedClip(
                    id: clipId,
                    sourceSessionIds: try Self.jsonString(from: partsToMerge.flatMap(\.source.sourceSessionIds)),
                    sourceChunkIds: try Self.jsonString(from: partsToMerge.flatMap(\.keptChunkIds)),
                    filePath: outputURL.path(),
                    clipType: "merged",
                    startTime: partsToMerge.map(\.keptRecordedStart).min() ?? .now,
                    endTime: partsToMerge.map(\.keptRecordedEnd).max() ?? .now,
                    durationSeconds: partsToMerge.reduce(0) { $0 + $1.keptDurationSeconds },
                    fileSizeBytes: Self.fileSize(at: outputURL),
                    codec: metadata.codec,
                    resolution: metadata.resolution,
                    mergeParts: summary.json
                )

                try await database.saveEditedClip(clip)
                clipsLibraryRefreshController.invalidate()

                mergeProgress = 1
                secondsLeft = nil
                phase = .finished(clipId: clipId, summary: summary)
                preview.stop()
            } catch {
                if let writtenURL {
                    try? FileManager.default.removeItem(at: writtenURL)
                }
                // Cancel already went back to Review; a cancelled export can fail with its
                // own error rather than `CancellationError`.
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                phase = .editing
                presentError(title: "Couldn't merge", message: error.localizedDescription)
            }
        }
    }

    /// Stops the merge, removes the unfinished file and goes back to Review.
    func cancelMerge() {
        guard phase == .merging else { return }
        mergeTask?.cancel()
        mergeTask = nil
        phase = .editing
        mergeProgress = 0
        secondsLeft = nil
    }

    func dismissError() {
        errorMessage = nil
    }

    private func updateProgress(_ progress: Double) {
        guard phase == .merging else { return }
        mergeProgress = min(max(progress, 0), 1)

        // Wait for a little progress so the first estimate isn't wild.
        if let mergeStartedAt, mergeProgress > 0.05 {
            let elapsed = Date.now.timeIntervalSince(mergeStartedAt)
            secondsLeft = elapsed / mergeProgress * (1 - mergeProgress)
        }
    }

    private func presentError(title: String, message: String) {
        errorTitle = title
        errorMessage = message
    }

    private static func summary(of parts: [MergePart]) -> MergedClipSummary {
        MergedClipSummary(
            parts: parts.enumerated().map { index, part in
                MergedClipSummary.Part(
                    index: index,
                    title: part.source.title,
                    durationSeconds: part.keptDurationSeconds,
                    isTrimmed: part.isTrimmed
                )
            }
        )
    }

    private static func jsonString(from values: [String]) throws -> String {
        let data = try JSONEncoder().encode(Array(Set(values)).sorted())
        return String(decoding: data, as: UTF8.self)
    }

    private static func fileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    deinit {
        loadTask?.cancel()
        prepareTask?.cancel()
        mergeTask?.cancel()
    }
}
