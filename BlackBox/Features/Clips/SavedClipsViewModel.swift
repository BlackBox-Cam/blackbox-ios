import Foundation
internal import AVFoundation
import Observation
import UIKit

@MainActor
@Observable
final class SavedClipsViewModel {
    private(set) var clips: Loadable<[EditedClip]> = .idle
    private(set) var isSelectingForMerge = false
    private(set) var selectedClipIds: Set<String> = []
    private(set) var isMerging = false
    private(set) var isDeleting = false
    private(set) var mergeProgress: Double = 0
    private(set) var errorTitle = "Clips Error"
    private(set) var errorMessage: String?
    private(set) var thumbnailsByClipID: [String: UIImage] = [:]

    private let database: DatabaseManagerProtocol
    private let videoEditorService: VideoEditorService
    private let storageService: StorageServiceProtocol
    private let clipsLibraryRefreshController: ClipsLibraryRefreshController

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var mergeTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var deleteTask: Task<Void, Never>?

    init(
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService,
        storageService: StorageServiceProtocol,
        clipsLibraryRefreshController: ClipsLibraryRefreshController
    ) {
        self.database = database
        self.videoEditorService = videoEditorService
        self.storageService = storageService
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
    }

    /// The segment chosen above the grid. Switching applies at once.
    var clipFilter: ClipFilter = .all

    /// Loaded clips that match `clipFilter`.
    var filteredClips: [EditedClip] {
        guard case .loaded(let allClips) = clips else { return [] }
        return allClips.filter { clipFilter.includes($0) }
    }

    /// "6 clips · 214 MB" under the Clips title.
    var librarySummary: String? {
        guard case .loaded(let allClips) = clips, !allClips.isEmpty else { return nil }
        let count = allClips.count
        let totalBytes = allClips.reduce(Int64(0)) { $0 + Int64($1.fileSizeBytes) }
        return "\(count.formatted(.number)) \(count == 1 ? "clip" : "clips") · \(totalBytes.formatted(.byteCount(style: .file)))"
    }

    var selectedClips: [EditedClip] {
        guard case .loaded(let allClips) = clips else { return [] }
        return allClips.filter { selectedClipIds.contains($0.id) }
    }

    var selectedMergeCandidates: [MergeCandidate] {
        selectedClips.map { .editedClip($0) }
    }

    var canMerge: Bool {
        selectedClipIds.count >= 2
    }

    var mergeButtonTitle: String {
        canMerge ? "Merge \(selectedClipIds.count.formatted(.number)) clips" : "Merge"
    }

    var formattedMergeProgress: String {
        mergeProgress.formatted(.percent.precision(.fractionLength(0)))
    }

    func onAppear() {
        guard case .idle = clips else { return }
        loadClips(showLoadingState: true)
    }

    func refresh() {
        loadClips(showLoadingState: false)
    }

    private func loadClips(showLoadingState: Bool) {
        loadTask?.cancel()
        if showLoadingState || !isShowingLoadedClips {
            clips = .loading
        }

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                let savedClips = try await database.fetchAllClips()
                clips = .loaded(savedClips)
                loadThumbnails(for: savedClips)
            } catch is CancellationError {
                return
            } catch {
                clips = .failed(error.localizedDescription)
            }
        }
    }

    func beginMergeSelection() {
        isSelectingForMerge = true
        selectedClipIds.removeAll()
    }

    func cancelMergeSelection() {
        isSelectingForMerge = false
        selectedClipIds.removeAll()
    }

    func toggleSelection(clipId: String) {
        if selectedClipIds.contains(clipId) {
            selectedClipIds.remove(clipId)
        } else {
            selectedClipIds.insert(clipId)
        }
    }

    func mergeSelectedClips() {
        guard canMerge, !isMerging else { return }

        let clipsToMerge = selectedClips.sorted { $0.createdAt < $1.createdAt }
        let codecs = Set(clipsToMerge.map(\.codec))
        let resolutions = Set(clipsToMerge.map(\.resolution))
        let requiresReencode = codecs.count > 1 || resolutions.count > 1

        isMerging = true
        mergeProgress = 0
        clearError()

        mergeTask?.cancel()
        mergeTask = Task { [weak self] in
            guard let self else { return }

            let clipId = UUID().uuidString

            do {
                let inputURLs = MediaPathResolver.resolveClipURLs(for: clipsToMerge)
                guard inputURLs.count == clipsToMerge.count else {
                    throw ClipFileError.missingClipFile
                }

                let outputURL = try await videoEditorService.exportMergedClip(
                    inputURLs: inputURLs,
                    clipId: clipId,
                    requiresReencode: requiresReencode,
                    progressHandler: { [weak self] progress in
                        await MainActor.run {
                            self?.mergeProgress = progress
                        }
                    }
                )
                let outputMetadata = try await videoEditorService.exportedVideoMetadata(at: outputURL)

                let mergedClip = EditedClip(
                    id: clipId,
                    sourceSessionIds: try flattenedSourceSessionIds(from: clipsToMerge),
                    sourceChunkIds: try flattenedSourceChunkIds(from: clipsToMerge),
                    filePath: outputURL.path(),
                    clipType: "merged",
                    startTime: clipsToMerge.first?.startTime ?? .now,
                    endTime: clipsToMerge.last?.endTime ?? .now,
                    durationSeconds: clipsToMerge.reduce(0) { $0 + $1.durationSeconds },
                    fileSizeBytes: try fileSize(at: outputURL),
                    codec: outputMetadata.codec,
                    resolution: outputMetadata.resolution
                )

                try await database.saveEditedClip(mergedClip)
                cancelMergeSelection()
                mergeProgress = 1
                refresh()
                clipsLibraryRefreshController.invalidate()
            } catch is CancellationError {
                return
            } catch {
                presentError(title: "Merge Failed", message: error.localizedDescription)
            }

            isMerging = false
        }
    }

    func dismissError() {
        errorTitle = "Clips Error"
        errorMessage = nil
    }

    func deleteClip(_ clip: EditedClip) {
        guard !isDeleting else { return }

        isDeleting = true
        clearError()
        deleteTask?.cancel()

        deleteTask = Task { [weak self] in
            guard let self else { return }
            defer { isDeleting = false }

            do {
                try await storageService.deleteClipData(clipId: clip.id, filePath: clip.filePath)
                try await database.deleteClip(id: clip.id)

                removeClipFromState(id: clip.id)
                thumbnailsByClipID.removeValue(forKey: clip.id)
                selectedClipIds.remove(clip.id)

                if isSelectingForMerge, selectedClipIds.isEmpty {
                    isSelectingForMerge = false
                }

                clipsLibraryRefreshController.invalidate()
            } catch is CancellationError {
                return
            } catch {
                presentError(title: "Delete Failed", message: error.localizedDescription)
            }
        }
    }

    func thumbnail(for clipId: String) -> UIImage? {
        thumbnailsByClipID[clipId]
    }

    func formattedDuration(for clip: EditedClip) -> String {
        let totalSeconds = max(Int(clip.durationSeconds.rounded(.down)), 0)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return "\(hours):\(twoDigits(minutes)):\(twoDigits(seconds))"
        }

        return "\(minutes):\(twoDigits(seconds))"
    }

    func formattedFileSize(for clip: EditedClip) -> String {
        Int64(clip.fileSizeBytes).formatted(.byteCount(style: .file))
    }

    func badgeTitle(for clip: EditedClip) -> String {
        clip.clipType == "merged" ? "Merged" : "Trimmed"
    }

    func shareConfirmationItem(for clip: EditedClip) -> ShareConfirmationItem {
        let fileURL = MediaPathResolver.resolveClipURL(for: clip) ?? URL(fileURLWithPath: clip.filePath)

        return ShareConfirmationItem(
            source: .file(fileURL),
            fileName: fileURL.lastPathComponent,
            durationSeconds: clip.durationSeconds,
            fileSizeBytes: clip.fileSizeBytes
        )
    }

    private func loadThumbnails(for clips: [EditedClip]) {
        thumbnailTask?.cancel()
        let clipsNeedingThumbnails = clips.filter { thumbnailsByClipID[$0.id] == nil }
        guard !clipsNeedingThumbnails.isEmpty else { return }

        thumbnailTask = Task { [weak self] in
            guard let self else { return }

            for clip in clipsNeedingThumbnails {
                if Task.isCancelled { return }

                do {
                    if let cachedImage = try await cachedThumbnail(for: clip.id) {
                        if Task.isCancelled { return }
                        thumbnailsByClipID[clip.id] = cachedImage
                        continue
                    }

                    let data = try await generateThumbnailData(for: clip)
                    if Task.isCancelled { return }
                    try await storageService.saveThumbnailData(data, clipId: clip.id)
                    if let image = UIImage(data: data) {
                        thumbnailsByClipID[clip.id] = image
                    }
                } catch {
                    continue
                }
            }
        }
    }

    private func cachedThumbnail(for clipId: String) async throws -> UIImage? {
        guard let data = try await storageService.fetchThumbnailData(clipId: clipId) else {
            return nil
        }
        return UIImage(data: data)
    }

    private func generateThumbnailData(for clip: EditedClip) async throws -> Data {
        guard let url = MediaPathResolver.resolveClipURL(for: clip) else {
            throw ClipFileError.missingClipFile
        }

        return try await Task.detached(priority: .utility) {
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 320, height: 180)
            let cgImage = try await generator.image(at: .zero).image
            let image = UIImage(cgImage: cgImage)
            guard let data = image.jpegData(compressionQuality: 0.8) else {
                throw CocoaError(.coderInvalidValue)
            }
            return data
        }.value
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }

    private func removeClipFromState(id: String) {
        guard case .loaded(let currentClips) = clips else { return }
        let updatedClips = currentClips.filter { $0.id != id }
        clips = .loaded(updatedClips)
    }

    private var isShowingLoadedClips: Bool {
        if case .loaded = clips {
            return true
        }
        return false
    }

    private func clearError() {
        errorTitle = "Clips Error"
        errorMessage = nil
    }

    private func presentError(title: String, message: String) {
        errorTitle = title
        errorMessage = message
    }

    private func flattenedSourceSessionIds(from clips: [EditedClip]) throws -> String {
        let values = try clips.flatMap { try decodedJSONArray($0.sourceSessionIds) }
        return try jsonString(from: values)
    }

    private func flattenedSourceChunkIds(from clips: [EditedClip]) throws -> String {
        let values = try clips.flatMap { try decodedJSONArray($0.sourceChunkIds) }
        return try jsonString(from: values)
    }

    private func decodedJSONArray(_ json: String) throws -> [String] {
        let data = Data(json.utf8)
        return try JSONDecoder().decode([String].self, from: data)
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
        thumbnailTask?.cancel()
        deleteTask?.cancel()
    }
}

private enum ClipFileError: LocalizedError {
    case missingClipFile

    var errorDescription: String? {
        "This clip file is no longer available."
    }
}
