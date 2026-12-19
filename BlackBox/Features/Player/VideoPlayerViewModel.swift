internal import AVFoundation
import Observation

@MainActor
@Observable
final class VideoPlayerViewModel {
    private(set) var playerState: Loadable<AVPlayer> = .idle
    private(set) var session: Loadable<Session> = .idle
    private(set) var clip: Loadable<EditedClip> = .idle

    /// Playback position and length, in seconds.
    private(set) var currentSeconds: Double = 0
    private(set) var durationSeconds: Double = 0
    private(set) var isPlaying = false
    private(set) var isScrubbing = false
    /// Real-world timing of the footage; `nil` for merged clips, which join separate drives.
    private(set) var timeline: PlaybackTimeline?
    private(set) var segmentCount = 0

    private(set) var isDeleting = false
    private(set) var deleteErrorMessage: String?

    private let source: PlaybackSource
    private let database: DatabaseManagerProtocol
    private let appSettings: AppSettings
    /// Only clips can be deleted from the player.
    private let storageService: StorageServiceProtocol?
    private let clipsLibraryRefreshController: ClipsLibraryRefreshController?

    @ObservationIgnored private var telemetry: DriveTelemetry?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var resumesAfterScrubbing = false

    /// How far the skip buttons move.
    static let skipInterval: Double = 10

    init(sessionId: String, database: DatabaseManagerProtocol, appSettings: AppSettings) {
        source = .session(sessionId)
        self.database = database
        self.appSettings = appSettings
        storageService = nil
        clipsLibraryRefreshController = nil
    }

    init(
        clipId: String,
        database: DatabaseManagerProtocol,
        appSettings: AppSettings,
        storageService: StorageServiceProtocol? = nil,
        clipsLibraryRefreshController: ClipsLibraryRefreshController? = nil
    ) {
        source = .clip(clipId)
        self.database = database
        self.appSettings = appSettings
        self.storageService = storageService
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
    }

    var canDeleteClip: Bool {
        guard case .clip = source, storageService != nil else { return false }
        return true
    }

    /// Deletes the clip's file, thumbnail and record. Returns `true` once it's gone.
    func deleteClip() async -> Bool {
        guard case .clip(let clipId) = source, let storageService, !isDeleting else { return false }
        isDeleting = true
        defer { isDeleting = false }
        pause()

        do {
            let filePath: String
            if case .loaded(let loadedClip) = clip {
                filePath = loadedClip.filePath
            } else if let fetched = try await database.fetchEditedClip(id: clipId) {
                filePath = fetched.filePath
            } else {
                return true
            }

            try await storageService.deleteClipData(clipId: clipId, filePath: filePath)
            try await database.deleteClip(id: clipId)
            clipsLibraryRefreshController?.invalidate()
            return true
        } catch {
            deleteErrorMessage = error.localizedDescription
            return false
        }
    }

    func dismissDeleteError() {
        deleteErrorMessage = nil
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
                        session = .failed("Drive not found")
                        clip = .idle
                        playerState = .failed("Drive not found")
                        return
                    }

                    let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
                    let sortedChunks = chunks.sorted { $0.startTime < $1.startTime }
                    let playableChunks = sortedChunks.filter { MediaPathResolver.resolveChunkURL(for: $0) != nil }
                    let availableURLs = MediaPathResolver.resolveChunkURLs(for: playableChunks)

                    guard !availableURLs.isEmpty else {
                        let message = "This drive’s video files are no longer on this phone."
                        session = .failed(message)
                        clip = .idle
                        playerState = .failed(message)
                        return
                    }

                    let points = try await database.fetchLocationPoints(sessionId: sessionId)
                    try Task.checkCancellation()

                    let player: AVPlayer
                    if availableURLs.count == 1, let firstURL = availableURLs.first {
                        player = AVPlayer(url: firstURL)
                    } else {
                        let composition = try await VideoCompositionBuilder.build(from: availableURLs)
                        player = AVPlayer(playerItem: AVPlayerItem(asset: composition))
                    }

                    timeline = PlaybackTimeline(chunks: playableChunks)
                    segmentCount = playableChunks.count
                    telemetry = DriveTelemetry(points: points)
                    session = .loaded(loadedSession)
                    clip = .idle
                    await attach(player)
                case .clip(let clipId):
                    guard let loadedClip = try await database.fetchEditedClip(id: clipId) else {
                        clip = .failed("Clip not found")
                        session = .idle
                        playerState = .failed("Clip not found")
                        return
                    }

                    guard let clipURL = MediaPathResolver.resolveClipURL(for: loadedClip) else {
                        let message = "This clip’s file is no longer on this phone."
                        clip = .failed(message)
                        session = .idle
                        playerState = .failed(message)
                        return
                    }

                    // A trimmed clip of one unbroken stretch of one drive has known speed and time.
                    // A cut of a merged clip doesn't: its recorded span is longer than its length.
                    if loadedClip.clipType == "trimmed",
                       Self.isContinuousRecording(loadedClip),
                       let sourceSessionId = Self.singleSourceSessionId(of: loadedClip) {
                        let points = try await database.fetchLocationPoints(sessionId: sourceSessionId)
                        timeline = PlaybackTimeline(
                            recordedStart: loadedClip.startTime,
                            duration: loadedClip.durationSeconds
                        )
                        telemetry = DriveTelemetry(points: points)
                    }
                    try Task.checkCancellation()

                    segmentCount = 1
                    clip = .loaded(loadedClip)
                    session = .idle
                    await attach(AVPlayer(url: clipURL))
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

    // MARK: - Transport

    func togglePlayPause() {
        guard case .loaded(let player) = playerState else { return }

        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            // From the end, play again from the start.
            if durationSeconds > 0, currentSeconds >= durationSeconds - 0.25 {
                seek(toSeconds: 0)
            }
            player.play()
            isPlaying = true
        }
    }

    func pause() {
        guard case .loaded(let player) = playerState else { return }
        player.pause()
        isPlaying = false
    }

    func skip(by seconds: Double) {
        seek(toSeconds: currentSeconds + seconds)
    }

    func beginScrubbing() {
        guard !isScrubbing, case .loaded(let player) = playerState else { return }
        isScrubbing = true
        resumesAfterScrubbing = isPlaying
        player.pause()
    }

    func scrub(toFraction fraction: Double) {
        seek(toSeconds: durationSeconds * min(max(fraction, 0), 1))
    }

    func endScrubbing() {
        guard isScrubbing, case .loaded(let player) = playerState else { return }
        isScrubbing = false
        if resumesAfterScrubbing {
            player.play()
            isPlaying = true
        }
    }

    private func seek(toSeconds seconds: Double) {
        guard case .loaded(let player) = playerState else { return }
        let target = min(max(seconds, 0), durationSeconds)
        currentSeconds = target
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    // MARK: - Display

    var progressFraction: Double {
        durationSeconds > 0 ? min(currentSeconds / durationSeconds, 1) : 0
    }

    var formattedElapsed: String {
        DisplayFormatting.playbackTime(currentSeconds)
    }

    /// "−30:14", with a true minus sign.
    var formattedRemaining: String {
        "\u{2212}\(DisplayFormatting.playbackTime(max(durationSeconds - currentSeconds, 0)))"
    }

    /// When the frame on screen was recorded; `nil` when that isn't known.
    var recordedDate: Date? {
        timeline?.recordedDate(atPlaybackSeconds: currentSeconds, playbackDuration: durationSeconds)
    }

    /// Speed, distance and top speed at the frame on screen; `nil` without location data.
    var currentReading: DriveTelemetry.Reading? {
        guard let recordedDate, let telemetry, !telemetry.isEmpty else { return nil }
        return telemetry.reading(at: recordedDate)
    }

    /// "16 DEC 2026 · 08:24:07 · 58 km/h" over the footage.
    var footageStamp: String? {
        guard let recordedDate else { return nil }
        let timestamp = DisplayFormatting.footageTimestamp(recordedDate)
        guard let currentReading else { return timestamp }
        return "\(timestamp) · \(appSettings.formatSpeed(currentReading.speedKmh))"
    }

    var speedUnitLabel: String {
        appSettings.speedUnitLabel
    }

    func formattedSpeedValue(_ speedKmh: Double) -> String {
        appSettings.formatSpeedValue(speedKmh)
    }

    /// Scrubber marks where one recorded segment joins the next.
    var segmentBoundaryFractions: [Double] {
        timeline?.segmentBoundaryFractions ?? []
    }

    var formattedSessionDate: String {
        switch source {
        case .session:
            guard case .loaded(let session) = session else { return "—" }
            return DisplayFormatting.dayAndTime(session.startTime)
        case .clip:
            guard case .loaded(let clip) = clip else { return "—" }
            return DisplayFormatting.dayAndTime(clip.createdAt)
        }
    }

    /// "42:18 · 9 segments joined" for a drive in several segments, else the length.
    var formattedSubtitle: String {
        let length = formattedSessionDuration
        guard case .session = source, segmentCount > 1 else { return length }
        return "\(length) · \(segmentCount.formatted(.number)) segments joined"
    }

    /// What a merged clip was made from, as saved with it.
    var mergeSummary: MergedClipSummary? {
        guard case .clip = source, case .loaded(let loadedClip) = clip else { return nil }
        return MergedClipSummary(json: loadedClip.mergeParts)
    }

    var formattedSessionDuration: String {
        switch source {
        case .session:
            guard case .loaded(let session) = session else { return "—" }
            let endTime = session.endTime ?? .now
            return DisplayFormatting.playbackTime(max(0, endTime.timeIntervalSince(session.startTime)))
        case .clip:
            guard case .loaded(let clip) = clip else { return "—" }
            return DisplayFormatting.playbackTime(clip.durationSeconds)
        }
    }

    // MARK: - Player setup

    private func attach(_ player: AVPlayer) async {
        if let item = player.currentItem,
           let duration = try? await item.asset.load(.duration),
           duration.seconds.isFinite {
            durationSeconds = max(duration.seconds, 0)
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            // Only `self`, weakly: the player keeps this closure, so capturing the player
            // would keep it alive forever.
            MainActor.assumeIsolated {
                self?.handleTimeUpdate(time)
            }
        }

        playerState = .loaded(player)
    }

    /// Also fires when playback starts, stops or jumps, so play state stays in step.
    private func handleTimeUpdate(_ time: CMTime) {
        guard !isScrubbing, case .loaded(let player) = playerState else { return }

        if time.seconds.isFinite {
            currentSeconds = min(max(time.seconds, 0), durationSeconds)
        }
        isPlaying = player.timeControlStatus != .paused
    }

    /// The clip's recorded start-to-end span matches its length, so playback maps straight
    /// onto real time.
    private static func isContinuousRecording(_ clip: EditedClip) -> Bool {
        abs(clip.endTime.timeIntervalSince(clip.startTime) - clip.durationSeconds) < 1
    }

    private static func singleSourceSessionId(of clip: EditedClip) -> String? {
        guard let data = clip.sourceSessionIds.data(using: .utf8),
              let ids = try? JSONDecoder().decode([String].self, from: data),
              ids.count == 1
        else { return nil }
        return ids.first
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
                fileSizeBytes: loadedSession.totalFileSizeBytes,
                videoLocationEnabled: loadedSession.videoLocationEnabled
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

    deinit {
        loadTask?.cancel()
    }
}

private enum PlaybackSource {
    case session(String)
    case clip(String)
}
