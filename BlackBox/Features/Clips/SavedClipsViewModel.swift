import Foundation
import Observation

@MainActor
@Observable
final class SavedClipsViewModel {
    private(set) var clips: Loadable<[EditedClip]> = .idle
    private(set) var isSelectingForMerge = false
    private(set) var selectedClipIds: Set<String> = []
    private(set) var isMerging = false
    private(set) var mergeProgress: Double = 0
    private(set) var errorMessage: String?

    private let database: DatabaseManagerProtocol
    private let videoEditorService: VideoEditorService

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var mergeTask: Task<Void, Never>?

    init(
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService
    ) {
        self.database = database
        self.videoEditorService = videoEditorService
    }

    var selectedClips: [EditedClip] {
        guard case .loaded(let allClips) = clips else { return [] }
        return allClips.filter { selectedClipIds.contains($0.id) }
    }

    var canMerge: Bool {
        selectedClipIds.count >= 2
    }

    var mergeButtonTitle: String {
        "Merge (\(selectedClipIds.count))"
    }

    var formattedMergeProgress: String {
        mergeProgress.formatted(.percent.precision(.fractionLength(0)))
    }

    func onAppear() {
        guard case .idle = clips else { return }
        loadClips()
    }

    func loadClips() {
        loadTask?.cancel()
        clips = .loading

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                let savedClips = try await database.fetchAllClips()
                clips = .loaded(savedClips)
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
        errorMessage = nil

        mergeTask?.cancel()
        mergeTask = Task { [weak self] in
            guard let self else { return }

            let clipId = UUID().uuidString
            let inputURLs = clipsToMerge.map { URL(fileURLWithPath: $0.filePath) }

            do {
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
                    codec: requiresReencode ? "reencoded" : (codecs.first ?? "unknown"),
                    resolution: requiresReencode ? "highest_quality" : (resolutions.first ?? "unknown")
                )

                try await database.saveEditedClip(mergedClip)
                cancelMergeSelection()
                mergeProgress = 1
                loadClips()
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }

            isMerging = false
        }
    }

    func dismissError() {
        errorMessage = nil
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
    }
}
