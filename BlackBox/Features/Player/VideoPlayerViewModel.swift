import AVFoundation
import Observation

@MainActor
@Observable
final class VideoPlayerViewModel {
    private(set) var playerState: Loadable<AVPlayer> = .idle
    private(set) var session: Loadable<Session> = .idle
    private(set) var clip: Loadable<EditedClip> = .idle

    private let source: PlaybackSource
    private let database: DatabaseManagerProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(sessionId: String, database: DatabaseManagerProtocol) {
        source = .session(sessionId)
        self.database = database
    }

    init(clipId: String, database: DatabaseManagerProtocol) {
        source = .clip(clipId)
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
        clip = .loading

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                switch source {
                case .session(let sessionId):
                    guard let loadedSession = try await database.fetchSession(id: sessionId) else {
                        session = .failed("Session not found")
                        clip = .idle
                        playerState = .failed("Session not found")
                        return
                    }

                    let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
                    let sortedChunks = chunks.sorted { $0.startTime < $1.startTime }
                    let availableURLs = MediaPathResolver.resolveChunkURLs(for: sortedChunks)

                    guard !availableURLs.isEmpty else {
                        let message = "This session’s recording files are no longer available."
                        session = .failed(message)
                        clip = .idle
                        playerState = .failed(message)
                        return
                    }

                    try Task.checkCancellation()

                    let player: AVPlayer
                    if availableURLs.count == 1, let firstURL = availableURLs.first {
                        player = AVPlayer(url: firstURL)
                    } else {
                        let composition = try await VideoCompositionBuilder.build(from: availableURLs)
                        let playerItem = AVPlayerItem(asset: composition)
                        player = AVPlayer(playerItem: playerItem)
                    }
                    session = .loaded(loadedSession)
                    clip = .idle
                    playerState = .loaded(player)
                case .clip(let clipId):
                    guard let loadedClip = try await database.fetchEditedClip(id: clipId) else {
                        clip = .failed("Clip not found")
                        session = .idle
                        playerState = .failed("Clip not found")
                        return
                    }

                    try Task.checkCancellation()

                    guard let clipURL = MediaPathResolver.resolveClipURL(for: loadedClip) else {
                        let message = "This clip file is no longer available."
                        clip = .failed(message)
                        session = .idle
                        playerState = .failed(message)
                        return
                    }

                    let player = AVPlayer(url: clipURL)
                    clip = .loaded(loadedClip)
                    session = .idle
                    playerState = .loaded(player)
                }
            } catch is CancellationError {
                return
            } catch {
                session = .failed(error.localizedDescription)
                clip = .failed(error.localizedDescription)
                playerState = .failed(error.localizedDescription)
            }
        }
    }

    var formattedSessionDate: String {
        switch source {
        case .session:
            guard case .loaded(let session) = session else {
                return "—"
            }

            return session.startTime.formatted(date: .abbreviated, time: .shortened)
        case .clip:
            guard case .loaded(let clip) = clip else {
                return "—"
            }

            return clip.createdAt.formatted(date: .abbreviated, time: .shortened)
        }
    }

    var formattedSessionDuration: String {
        switch source {
        case .session:
            guard case .loaded(let session) = session else {
                return "—"
            }

            let endTime = session.endTime ?? .now
            return formattedDuration(seconds: max(0, Int(endTime.timeIntervalSince(session.startTime))))
        case .clip:
            guard case .loaded(let clip) = clip else {
                return "—"
            }

            return formattedDuration(seconds: max(0, Int(clip.durationSeconds.rounded(.down))))
        }
    }

    var shareConfirmationItem: ShareConfirmationItem? {
        switch source {
        case .session:
            guard case .loaded(let loadedSession) = session else {
                return nil
            }

            let durationSeconds = max(
                0,
                (loadedSession.endTime ?? .now).timeIntervalSince(loadedSession.startTime)
            )

            return ShareConfirmationItem(
                source: .session(loadedSession.id),
                fileName: "Session-\(loadedSession.startTime.formatted(date: .numeric, time: .omitted)).mp4",
                durationSeconds: durationSeconds,
                fileSizeBytes: loadedSession.totalFileSizeBytes
            )
        case .clip:
            guard case .loaded(let loadedClip) = clip else {
                return nil
            }

            let clipURL = MediaPathResolver.resolveClipURL(for: loadedClip) ?? URL(fileURLWithPath: loadedClip.filePath)
            return ShareConfirmationItem(
                source: .file(clipURL),
                fileName: clipURL.lastPathComponent,
                durationSeconds: loadedClip.durationSeconds,
                fileSizeBytes: loadedClip.fileSizeBytes
            )
        }
    }

    private func formattedDuration(seconds totalSeconds: Int) -> String {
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

private enum PlaybackSource {
    case session(String)
    case clip(String)
}
