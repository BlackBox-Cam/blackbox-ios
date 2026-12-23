import Foundation
internal import AVFoundation
import Observation
import UIKit

@MainActor
@Observable
final class SavedClipsViewModel {
    private(set) var clips: Loadable<[EditedClip]> = .idle
    private(set) var isDeleting = false
    private(set) var errorTitle = "Clips Error"
    private(set) var errorMessage: String?
    private(set) var thumbnailsByClipID: [String: UIImage] = [:]

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol
    private let clipsLibraryRefreshController: ClipsLibraryRefreshController

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var deleteTask: Task<Void, Never>?

    init(
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol,
        clipsLibraryRefreshController: ClipsLibraryRefreshController
    ) {
        self.database = database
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

    /// "3 kept clips · 1.1 GB" while any clip is kept.
    var keptSummary: String? {
        guard case .loaded(let allClips) = clips else { return nil }
        let kept = allClips.filter { $0.isProtected == true }
        guard !kept.isEmpty else { return nil }
        let bytes = kept.reduce(Int64(0)) { $0 + $1.fileSizeBytes }
        return "\(kept.count.formatted(.number)) kept \(kept.count == 1 ? "clip" : "clips") · \(DisplayFormatting.fileSize(bytes))."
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

    func dismissError() {
        errorTitle = "Clips Error"
        errorMessage = nil
    }

    func toggleProtection(for clip: EditedClip) async {
        do {
            try await database.setClipProtection(id: clip.id, protected: clip.isProtected != true)
            refresh()
        } catch {
            presentError(title: "Couldn’t change protection", message: error.localizedDescription)
        }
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

        return try await VideoFrameGenerator.jpegData(from: url, atSeconds: 0)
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

    deinit {
        loadTask?.cancel()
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
