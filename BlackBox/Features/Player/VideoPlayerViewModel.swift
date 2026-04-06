import AVFoundation
import Observation

@MainActor
@Observable
final class VideoPlayerViewModel {
    private(set) var playerState: Loadable<AVPlayer> = .idle

    private let sessionId: String
    private let database: DatabaseManagerProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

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

                let playerItem = AVPlayerItem(asset: composition)
                let player = AVPlayer(playerItem: playerItem)
                playerState = .loaded(player)
            } catch is CancellationError {
                return
            } catch {
                playerState = .failed(error.localizedDescription)
            }
        }
    }

    deinit {
        loadTask?.cancel()
    }
}
