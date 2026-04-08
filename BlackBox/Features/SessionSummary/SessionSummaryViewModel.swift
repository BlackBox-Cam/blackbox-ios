import Foundation
import Observation

@MainActor
@Observable
final class SessionSummaryViewModel {
    private(set) var session: Loadable<Session> = .idle
    private(set) var locationPointCount: Int = 0
    private(set) var chunkCount: Int = 0
    private(set) var isDeleting = false

    private let sessionId: String
    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        sessionId: String,
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol
    ) {
        self.sessionId = sessionId
        self.database = database
        self.storageService = storageService
    }

    func onAppear() {
        guard case .idle = session else { return }

        session = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                guard let loadedSession = try await database.fetchSession(id: sessionId) else {
                    session = .failed("Session not found")
                    return
                }

                let locationPoints = try await database.fetchLocationPoints(sessionId: sessionId)
                let videoChunks = try await database.fetchVideoChunks(sessionId: sessionId)
                try Task.checkCancellation()

                locationPointCount = locationPoints.count
                chunkCount = videoChunks.count
                session = .loaded(loadedSession)
            } catch is CancellationError {
                return
            } catch {
                session = .failed(error.localizedDescription)
            }
        }
    }

    var formattedDuration: String {
        guard case .loaded(let loadedSession) = session else { return "--:--:--" }

        let totalSeconds = max(0, Int((loadedSession.endTime ?? .now).timeIntervalSince(loadedSession.startTime)))
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60

        return "\(twoDigits(hours)):\(twoDigits(minutes)):\(twoDigits(seconds))"
    }

    var formattedDistance: String {
        guard case .loaded(let loadedSession) = session else { return "0 m" }

        if loadedSession.totalDistanceMetres >= 1_000 {
            return "\((loadedSession.totalDistanceMetres / 1_000).formatted(.number.precision(.fractionLength(1)))) km"
        }

        return "\(loadedSession.totalDistanceMetres.formatted(.number.precision(.fractionLength(0)))) m"
    }

    var formattedAverageSpeed: String {
        formattedSpeed(\.averageSpeedKmh)
    }

    var formattedTopSpeed: String {
        formattedSpeed(\.topSpeedKmh)
    }

    var formattedLocationPointCount: String {
        locationPointCount.formatted(.number)
    }

    var formattedFileSize: String {
        guard case .loaded(let loadedSession) = session else { return "0 bytes" }
        return loadedSession.totalFileSizeBytes.formatted(.byteCount(style: .file))
    }

    var shareConfirmationItem: ShareConfirmationItem? {
        guard case .loaded(let loadedSession) = session else { return nil }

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
    }

    func deleteSession() async -> Bool {
        guard !isDeleting else { return false }

        isDeleting = true
        defer { isDeleting = false }

        do {
            try await storageService.deleteSessionData(sessionId: sessionId)
            try await database.deleteSession(id: sessionId)
            return true
        } catch {
            session = .failed(error.localizedDescription)
            return false
        }
    }

    private func formattedSpeed(_ keyPath: KeyPath<Session, Double>) -> String {
        guard case .loaded(let loadedSession) = session else { return "0 km/h" }

        let formattedValue = loadedSession[keyPath: keyPath].formatted(
            .number
                .precision(.fractionLength(0))
                .rounded(rule: .toNearestOrAwayFromZero)
        )
        return "\(formattedValue) km/h"
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }

    deinit {
        loadTask?.cancel()
    }
}
