internal import AVFoundation
import Observation
import MapKit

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
    private(set) var usesDualCamera = false
    private(set) var selectedCameraRole: TripVideoRole?
    private(set) var cameraNotice: String?
    private(set) var hasCameraCoverageGaps = false
    private(set) var combinedState: TripVideoOutput.State?
    private(set) var combinedError: String?
    private(set) var isRetryingCombined = false
    private var selectedFileSize: Int64 = 0
    private var selectedAudioIncluded: Bool?
    @ObservationIgnored private var requestedRecordedDate: Date?
    @ObservationIgnored private var seekID: UUID?
    private let initialBookmarkTime: Date?

    private(set) var isDeleting = false
    private(set) var deleteErrorMessage: String?

    private(set) var route: Loadable<RecordedRoute?> = .idle
    private(set) var bookmarks: [TripBookmark] = []
    private(set) var bookmarkMessage: String?
    private(set) var isMarking = false
    private(set) var selectedBookmark: TripBookmark?
    /// A clip that automatic cleanup skips.
    private(set) var isKept = false
    private(set) var isUpdatingKept = false
    private(set) var keptError: String?
    /// "Today, 08:12" for the drive a clip was cut from; `nil` when it came from several drives
    /// or the drive has been deleted.
    private(set) var sourceDriveTitle: String?
    /// The clip came from one drive (deleted or not), so the screen can say where it came from.
    private(set) var hasSingleSourceDrive = false
    static let noFootageNotice = "This view has no footage at that moment."

    /// True when the chosen view has nothing at the requested time, so the footage area says so.
    var isMissingFootageHere: Bool { cameraNotice == Self.noFootageNotice }

    /// Times of suggested moments still waiting for Keep or Dismiss, while the pilot is on.
    private(set) var suggestionTimes: [Date] = []
    @ObservationIgnored private var pendingBookmark: TripBookmark?
    @ObservationIgnored private var reviewTask: Task<Void, Never>?
    @ObservationIgnored private var cameraTimelines: [TripVideoRole: PlaybackTimeline] = [:]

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

    init(
        sessionId: String, database: DatabaseManagerProtocol, appSettings: AppSettings,
        storageService: StorageServiceProtocol? = nil, bookmarkTime: Date? = nil,
        role: TripVideoRole? = nil
    ) {
        source = .session(sessionId)
        selectedCameraRole = role == .single ? nil : role
        initialBookmarkTime = bookmarkTime
        requestedRecordedDate = bookmarkTime
        self.database = database
        self.appSettings = appSettings
        self.storageService = storageService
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
        initialBookmarkTime = nil
        self.database = database
        self.appSettings = appSettings
        self.storageService = storageService
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
    }

    /// Keeps the clip from automatic cleanup, or lets cleanup remove it again.
    func setKept(_ kept: Bool) async {
        guard case .clip(let clipId) = source, !isUpdatingKept, kept != isKept else { return }
        isUpdatingKept = true
        keptError = nil
        defer { isUpdatingKept = false }
        do {
            try await database.setClipProtection(id: clipId, protected: kept)
            isKept = kept
            clipsLibraryRefreshController?.invalidate()
        } catch {
            keptError = kept ? "Couldn’t keep this clip. Try again." : "Couldn’t change this clip. Try again."
        }
    }

    /// "0:45 · Rear only · 46 MB" under a clip's title.
    var clipSubtitle: String? {
        guard case .loaded(let loadedClip) = clip else { return nil }
        var parts = [DisplayFormatting.playbackTime(loadedClip.durationSeconds)]
        if let role = loadedClip.sourceRole, role != .single { parts.append(role.title) }
        parts.append(DisplayFormatting.fileSize(loadedClip.fileSizeBytes))
        return parts.joined(separator: " · ")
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
        if case .idle = playerState { loadPlayer() }
        loadTripReview()
    }

    func loadPlayer() {
        loadTask?.cancel()
        seekID = nil
        if case .loaded(let previous) = playerState {
            previous.pause()
            previous.currentItem?.cancelPendingSeeks()
            if let timeObserver { previous.removeTimeObserver(timeObserver) }
        }
        timeObserver = nil
        currentSeconds = 0
        selectedAudioIncluded = nil
        durationSeconds = 0
        isPlaying = false
        timeline = nil
        cameraNotice = nil
        playerState = .loading
        session = .loading
        clip = .loading

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                switch source {
                case .session(let sessionId):
                    try await loadSession(id: sessionId)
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

                    if let sourceSessionId = Self.singleSourceSessionId(of: loadedClip) {
                        hasSingleSourceDrive = true
                        if let source = try? await database.fetchSession(id: sourceSessionId) {
                            sourceDriveTitle = DisplayFormatting.dayAndTime(source.startTime)
                        }
                    }
                    isKept = loadedClip.isProtected == true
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

    private func loadSession(id: String) async throws {
        guard let loaded = try await database.fetchSession(id: id) else {
            session = .failed("Drive not found")
            clip = .idle
            playerState = .failed("Drive not found")
            return
        }
        let chunks = try await database.fetchVideoChunks(sessionId: id, role: nil)
        let resolved = chunks.sorted { ($0.startTime, $0.id) < ($1.startTime, $1.id) }.compactMap { chunk in
            MediaPathResolver.resolveChunkURL(for: chunk).map { (chunk, $0) }
        }
        let outputs = loaded.usesDualCamera == true ? try await database.fetchTripVideoOutputs(sessionID: id) : []
        let points = try await database.fetchLocationPoints(sessionId: id)
        try Task.checkCancellation()
        session = .loaded(loaded)
        clip = .idle
        telemetry = DriveTelemetry(points: points)
        usesDualCamera = loaded.usesDualCamera == true
        if usesDualCamera, selectedCameraRole == nil {
            selectedCameraRole = resolved.first(where: { $0.0.role == .rear }) != nil ? .rear
                : (resolved.first(where: { $0.0.role == .front }) != nil ? .front : .combined)
        }
        let role = selectedCameraRole ?? .single
        let combined = outputs.first { $0.role == .combined }
        combinedState = combined?.state
        cameraTimelines = [:]
        if usesDualCamera {
            let originals = resolved.map { $0.0 }
            for role in [TripVideoRole.rear, .front] {
                cameraTimelines[role] = PlaybackTimeline(chunks: originals, role: role)
            }
            if let combined, MediaPathResolver.resolveTripVideoOutputURL(for: combined) != nil {
                let ranges = combined.recordedSpans?.map(\.range)
                    ?? CombinedVideoCoverage(chunks: originals).sections.map(\.range)
                cameraTimelines[.combined] = PlaybackTimeline(ranges: ranges)
            }
        }

        if role == .combined {
            guard let combined, let url = MediaPathResolver.resolveTripVideoOutputURL(for: combined) else {
                playerState = combinedState == .pending ? .loading : .failed("Combined video is unavailable.")
                if requestedRecordedDate != nil { cameraNotice = "Combined is unavailable at the requested moment." }
                return
            }
            let ranges = combined.recordedSpans?.map(\.range)
                ?? CombinedVideoCoverage(chunks: resolved.map { $0.0 }).sections.map(\.range)
            timeline = PlaybackTimeline(ranges: ranges)
            segmentCount = ranges.count
            selectedFileSize = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            await attach(AVPlayer(url: url))
            return
        }

        if usesDualCamera {
            let coverage = CombinedVideoCoverage(chunks: resolved.map { $0.0 })
            hasCameraCoverageGaps = coverage.sections.contains { role == .rear ? $0.rear == nil : $0.front == nil }
        }
        let media = resolved.filter { $0.0.role == role }
        guard let first = media.first else {
            playerState = .failed(usesDualCamera
                ? "\(role.title) footage is unavailable."
                : "This drive’s video files are no longer on this phone.")
            if usesDualCamera, requestedRecordedDate != nil {
                cameraNotice = Self.noFootageNotice
            }
            return
        }
        let player: AVPlayer
        var playableChunks = media.map { $0.0 }
        if media.count == 1 {
            let asset = AVURLAsset(url: first.1)
            if let duration = try? await asset.load(.duration).seconds {
                playableChunks[0].playableDuration = duration
            }
            player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        } else {
            let result = try await VideoCompositionBuilder.buildWithDurations(from: media.map { $0.1 })
            for (index, duration) in result.durations.enumerated() {
                playableChunks[index].playableDuration = duration
            }
            player = AVPlayer(playerItem: AVPlayerItem(asset: result.composition))
        }
        try Task.checkCancellation()
        timeline = PlaybackTimeline(chunks: playableChunks, role: role)
        segmentCount = playableChunks.count
        selectedFileSize = playableChunks.reduce(0) { $0 + $1.fileSizeBytes }
        await attach(player)
    }

    func selectCameraRole(_ role: TripVideoRole) {
        guard usesDualCamera, role != selectedCameraRole else { return }
        requestedRecordedDate = requestedRecordedDate ?? recordedDate
        selectedCameraRole = role
        loadPlayer()
    }

    func refreshCombinedCamera() async {
        guard usesDualCamera, case .session(let id) = source,
              let outputs = try? await database.fetchTripVideoOutputs(sessionID: id),
              !Task.isCancelled else { return }
        let saved = outputs.first { $0.role == .combined }
        let state = saved?.state
        let changed = state != combinedState
        combinedState = state
        guard selectedCameraRole == .combined else { return }
        if changed {
            loadPlayer()
        } else if case .failed = playerState, let saved, MediaPathResolver.resolveTripVideoOutputURL(for: saved) != nil {
            loadPlayer()
        }
    }

    func retryCombinedCamera() async {
        guard usesDualCamera, !isRetryingCombined, let storageService,
              case .session(let id) = source else { return }
        isRetryingCombined = true
        combinedError = nil
        if selectedCameraRole == .combined { playerState = .loading }
        defer { isRetryingCombined = false }
        do {
            try await CombinedVideoRenderer.render(sessionID: id, database: database, storage: storageService)
        } catch is CancellationError {
            return
        } catch {
            combinedError = error.localizedDescription
            if selectedCameraRole == .combined { playerState = .failed("Combined video is unavailable.") }
        }
        await refreshCombinedCamera()
        if selectedCameraRole == .combined, combinedState == .ready, case .loading = playerState {
            loadPlayer()
        }
    }

    var isTripPlayback: Bool {
        if case .session = source { return true }
        return false
    }

    var playbackCoordinate: CLLocationCoordinate2D? {
        guard let recordedDate, case .loaded(let route) = route else { return nil }
        return route?.playbackCoordinate(at: recordedDate)
    }

    var alternateCameraRoles: [TripVideoRole] {
        guard let date = requestedRecordedDate, cameraNotice != nil else { return [] }
        return [TripVideoRole.rear, .front, .combined].filter { role in
            role != selectedCameraRole && cameraTimelines[role]?.playbackSeconds(atRecordedDate: date, playbackDuration: 0) != nil
        }
    }

    func seek(toRecordedTime date: Date) {
        requestedRecordedDate = date
        guard case .loaded = playerState,
              let position = timeline?.playbackSeconds(atRecordedDate: date, playbackDuration: durationSeconds)
        else {
            pause()
            cameraNotice = Self.noFootageNotice
            return
        }
        seek(toSeconds: position, preserveRecordedRequest: true)
    }

    func seek(from coordinate: CLLocationCoordinate2D) {
        guard case .loaded(let route) = route,
              let time = route?.playbackAnchor(near: coordinate, preferredTime: requestedRecordedDate ?? recordedDate)
        else {
            requestedRecordedDate = nil
            cameraNotice = "No recorded GPS point or section is available here."
            return
        }
        selectedBookmark = nil
        seek(toRecordedTime: time)
    }

    func selectBookmark(_ bookmark: TripBookmark) {
        selectedBookmark = bookmark
        seek(toRecordedTime: bookmark.timestamp)
    }

    var canClipBookmark: Bool {
        guard let selectedBookmark, case .loaded = playerState else { return false }
        return timeline?.playbackSeconds(atRecordedDate: selectedBookmark.timestamp, playbackDuration: durationSeconds) != nil
    }

    func markMoment() async {
        guard case .session(let id) = source, !isMarking, let date = recordedDate else { return }
        isMarking = true
        defer { isMarking = false }
        if case .loading = route { await reviewTask?.value }
        let recordedPosition: TripBookmark.Position?
        if case .loaded(let loadedRoute) = route, let point = loadedRoute?.playbackCoordinate(at: date) {
            recordedPosition = .init(latitude: point.latitude, longitude: point.longitude)
        } else {
            recordedPosition = nil
        }
        let bookmark = pendingBookmark ?? TripBookmark(
            id: UUID(), sessionID: id, timestamp: date, origin: .playback, position: recordedPosition
        )
        do {
            try await database.saveBookmark(bookmark)
            pendingBookmark = nil
            bookmarks = try await database.fetchBookmarks(sessionID: id)
            selectedBookmark = bookmarks.first { $0.id == bookmark.id }
            bookmarkMessage = "Moment marked"
        } catch {
            pendingBookmark = bookmark
            bookmarkMessage = "Couldn’t mark moment. Tap again to retry."
        }
    }

    func deleteBookmark(_ bookmark: TripBookmark) async {
        do {
            try await database.deleteBookmark(bookmark)
            bookmarks.removeAll { $0.id == bookmark.id }
            if selectedBookmark?.id == bookmark.id { selectedBookmark = nil }
        } catch {
            bookmarkMessage = "Couldn’t delete moment."
        }
    }

    private func loadTripReview() {
        guard case .session(let id) = source, reviewTask == nil else { return }
        route = .loading
        reviewTask = Task { [weak self] in
            guard let self else { return }
            do {
                guard let session = try await database.fetchSession(id: id) else { route = .loaded(nil); return }
                if IncidentPilot.isEnabled,
                   let pending = try? await database.fetchIncidentSuggestions(sessionID: id), !Task.isCancelled {
                    suggestionTimes = pending.map(\.timestamp)
                }
                if let saved = try? await database.fetchBookmarks(sessionID: id), !Task.isCancelled {
                    bookmarks = saved
                    if selectedBookmark == nil, let date = initialBookmarkTime {
                        selectedBookmark = saved.first { abs($0.timestamp.timeIntervalSince(date)) < 0.001 }
                    }
                }
                let loaded = try await RecordedRouteLoader(database: database).load(session)
                try Task.checkCancellation()
                route = .loaded(loaded)
            } catch is CancellationError {
                route = .idle
            } catch {
                route = .failed("The recorded route could not be loaded.")
            }
        }
    }

    // MARK: - Transport

    func togglePlayPause() {
        guard case .loaded(let player) = playerState else { return }
        requestedRecordedDate = nil
        cameraNotice = nil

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

    private func seek(toSeconds seconds: Double, preserveRecordedRequest: Bool = false) {
        guard case .loaded(let player) = playerState else { return }
        if !preserveRecordedRequest { requestedRecordedDate = nil }
        cameraNotice = nil
        let target = min(max(seconds, 0), durationSeconds)
        let request = UUID()
        seekID = request
        currentSeconds = target
        player.currentItem?.cancelPendingSeeks()
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero, toleranceAfter: .zero
        ) { [weak self] completed in
            Task { @MainActor [weak self] in
                guard let self, seekID == request else { return }
                seekID = nil
                if completed { requestedRecordedDate = nil }
            }
        }
    }

    func stopWhenLeaving() {
        pause()
        seekID = nil
        if case .loaded(let player) = playerState { player.currentItem?.cancelPendingSeeks() }
        if case .loading = playerState {
            loadTask?.cancel()
            playerState = .idle
        }
        if case .loading = route {
            reviewTask?.cancel()
            reviewTask = nil
            route = .idle
        }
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

    /// "42:18 · 3 views · 3 moments" for a both-cameras drive, "42:18 · 9 segments joined · 2
    /// moments" for a drive in several segments, else the length.
    var formattedSubtitle: String {
        var parts = [formattedSessionDuration]
        guard case .session = source else { return parts[0] }
        if usesDualCamera {
            parts.append("3 views")
        } else if segmentCount > 1 {
            parts.append("\(segmentCount.formatted(.number)) segments joined")
        }
        let moments = bookmarks.count + suggestionTimes.count
        if moments > 0 { parts.append(moments == 1 ? "1 moment" : "\(moments.formatted(.number)) moments") }
        return parts.joined(separator: " · ")
    }

    /// A moment on the playback bar: where it falls, and whether it's a suggestion.
    struct MomentMark: Identifiable, Hashable {
        let id: Date
        let fraction: Double
        let isSuggested: Bool
    }

    /// Marked and suggested moments this view has footage for, placed on the playback bar.
    var momentMarks: [MomentMark] {
        guard let timeline, durationSeconds > 0 else { return [] }
        func mark(_ date: Date, suggested: Bool) -> MomentMark? {
            guard let seconds = timeline.playbackSeconds(atRecordedDate: date, playbackDuration: durationSeconds) else { return nil }
            return MomentMark(id: date, fraction: min(max(seconds / durationSeconds, 0), 1), isSuggested: suggested)
        }
        return bookmarks.compactMap { mark($0.timestamp, suggested: false) }
            + suggestionTimes.compactMap { mark($0, suggested: true) }
    }

    /// Where Rear only or Front only skips a stretch the other camera recorded, as fractions
    /// of the bar: the camera stopped there, rather than the drive pausing.
    var cameraGapFractions: [Double] {
        guard usesDualCamera, let role = selectedCameraRole, role == .rear || role == .front,
              let timeline, let other = cameraTimelines[role == .rear ? .front : .rear],
              durationSeconds > 0 else { return [] }
        return zip(timeline.segments, timeline.segments.dropFirst()).compactMap { previous, next in
            let gap = next.recordedStart.timeIntervalSince(previous.recordedEnd)
            guard gap > 1 else { return nil }
            let middle = previous.recordedEnd.addingTimeInterval(gap / 2)
            guard other.playbackSeconds(atRecordedDate: middle, playbackDuration: 0) != nil,
                  let seconds = timeline.playbackSeconds(atRecordedDate: next.recordedStart, playbackDuration: durationSeconds)
            else { return nil }
            return min(max(seconds / durationSeconds, 0), 1)
        }
    }

    /// True for two seconds either side of a marked moment, so Mark reads "Marked".
    var isAtMarkedMoment: Bool {
        guard let recordedDate else { return false }
        return bookmarks.contains { abs($0.timestamp.timeIntervalSince(recordedDate)) <= 2 }
    }

    /// Seeks to a recorded time and starts playing, for Play from a place.
    func play(fromRecordedTime date: Date) {
        seek(toRecordedTime: date)
        if case .loaded(let player) = playerState, cameraNotice == nil, !isPlaying {
            player.play()
            isPlaying = true
        }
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

        if usesDualCamera, let asset = player.currentItem?.asset,
           let tracks = try? await asset.loadTracks(withMediaType: .audio) {
            selectedAudioIncluded = !tracks.isEmpty
        }
        guard !Task.isCancelled else { return }
        let observedPlayer = ObjectIdentifier(player)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            // Only `self`, weakly: the player keeps this closure, so capturing the player
            // would keep it alive forever.
            MainActor.assumeIsolated {
                guard let self, case .loaded(let current) = self.playerState,
                      ObjectIdentifier(current) == observedPlayer else { return }
                self.handleTimeUpdate(time)
            }
        }

        playerState = .loaded(player)
        if let requestedRecordedDate {
            if let position = timeline?.playbackSeconds(atRecordedDate: requestedRecordedDate, playbackDuration: durationSeconds) {
                seek(toSeconds: position, preserveRecordedRequest: true)
            } else {
                cameraNotice = Self.noFootageNotice
            }
        }
    }

    /// Also fires when playback starts, stops or jumps, so play state stays in step.
    private func handleTimeUpdate(_ time: CMTime) {
        guard seekID == nil, !isScrubbing, case .loaded(let player) = playerState else { return }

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
            guard case .loaded(let loadedSession) = session, case .loaded = playerState else { return nil }
            if let role = selectedCameraRole {
                return ShareConfirmationItem(
                    source: .cameraView(loadedSession.id, role),
                    fileName: "\(role.title).mp4", durationSeconds: durationSeconds,
                    fileSizeBytes: selectedFileSize, videoLocationEnabled: loadedSession.videoLocationEnabled,
                    audioIncluded: selectedAudioIncluded
                )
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
        reviewTask?.cancel()
    }
}

private enum PlaybackSource {
    case session(String)
    case clip(String)
}
