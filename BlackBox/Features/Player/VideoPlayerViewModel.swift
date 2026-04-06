import AVFoundation
import Observation

@MainActor
@Observable
final class VideoPlayerViewModel {
    private(set) var playerState: Loadable<AVPlayer> = .idle
    private(set) var session: Loadable<Session> = .idle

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
        session = .loading

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                guard let loadedSession = try await database.fetchSession(id: sessionId) else {
                    session = .failed("Session not found")
                    playerState = .failed("Session not found")
                    return
                }

                let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
                let urls = chunks.map { URL(fileURLWithPath: $0.filePath) }
                let composition = try await VideoCompositionBuilder.build(from: urls)
                try Task.checkCancellation()

                let playerItem = AVPlayerItem(asset: composition)
                let player = AVPlayer(playerItem: playerItem)
                session = .loaded(loadedSession)
                playerState = .loaded(player)
            } catch is CancellationError {
                return
            } catch {
                session = .failed(error.localizedDescription)
                playerState = .failed(error.localizedDescription)
            }
        }
    }

    var formattedSessionDate: String {
        guard case .loaded(let session) = session else {
            return "—"
        }

        return session.startTime.formatted(date: .abbreviated, time: .shortened)
    }

    var formattedSessionDuration: String {
        guard case .loaded(let session) = session else {
            return "—"
        }

        let endTime = session.endTime ?? .now
        let totalSeconds = max(0, Int(endTime.timeIntervalSince(session.startTime)))
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return "\(hours):\(twoDigits(minutes)):\(twoDigits(seconds))"
        }

        return "\(minutes):\(twoDigits(seconds))"
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }

    deinit {
        loadTask?.cancel()
    }
}
