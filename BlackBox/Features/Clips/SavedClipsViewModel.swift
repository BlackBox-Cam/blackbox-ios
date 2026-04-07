import Foundation
import Observation

@MainActor
@Observable
final class SavedClipsViewModel {
    private(set) var clips: Loadable<[EditedClip]> = .idle
    private(set) var isSelectingForMerge = false
    private(set) var selectedClipIds: Set<String> = []

    private let database: DatabaseManagerProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(database: DatabaseManagerProtocol) {
        self.database = database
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

    deinit {
        loadTask?.cancel()
    }
}
