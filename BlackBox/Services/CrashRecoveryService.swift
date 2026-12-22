import Foundation
import OSLog

struct CrashRecoveryService: Sendable {
    private let database: DatabaseManagerProtocol
    private let logger = Logger(subsystem: "blackbox", category: "crash-recovery")

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    func recoverIfNeeded() async {
        let sessions: [Session]
        do {
            sessions = try await database.fetchAllSessions()
        } catch {
            logger.error("Crash recovery: failed to fetch sessions: \(String(describing: error), privacy: .public)")
            return
        }

        let candidates = sessions.filter { $0.status == "active" || $0.status == "paused" }
        guard !candidates.isEmpty else { return }

        for session in candidates {
            await recoverSession(session)
        }
    }

    private func recoverSession(_ session: Session) async {
        do {
            let chunks: [VideoChunk] = switch session.recordingMode {
            case .video: try await database.fetchVideoChunks(sessionId: session.id, role: nil)
            case .noMedia: []
            }
            let lastCheckpoint = try await database.fetchLocationPoints(sessionId: session.id)
                .last?.timestamp
            let trace = try await database.fetchTraceDistance(sessionID: session.id)
            let latestEvidence = [
                session.startTime,
                session.lastRecordedAt,
                session.endTime,
                lastCheckpoint,
                trace.lastFix?.timestamp,
                chunks.map(\.endTime).max()
            ].compactMap { $0 }.max() ?? session.startTime

            var updated = session
            updated.status = "completed"
            updated.stopReason = .interrupted
            if trace.lastFix != nil || session.distanceCoverage != nil {
                let distance = trace.result(isIncomplete: true)
                updated.traceIncomplete = true
                updated.totalDistanceMetres = distance.metres
                updated.distanceCoverage = distance.coverage
            }
            updated.endTime = latestEvidence
            updated.totalFileSizeBytes = chunks.reduce(into: Int64(0)) { total, chunk in
                total += chunk.fileSizeBytes
            }
            if let checkpointDuration = session.activeDurationSeconds {
                updated.activeDurationSeconds = max(checkpointDuration, finalizedVideoDuration(chunks))
            }

            try await database.saveSession(updated)
            logger.notice("Recovered session \(session.id, privacy: .public) (\(chunks.count, privacy: .public) chunks, \(updated.recordingMode.rawValue, privacy: .public))")
        } catch {
            logger.error("Crash recovery: failed to recover session \(session.id, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }

    private func finalizedVideoDuration(_ chunks: [VideoChunk]) -> TimeInterval {
        var latestEnd: Date?
        var duration: TimeInterval = 0

        for chunk in chunks.sorted(by: { $0.startTime < $1.startTime }) {
            let start = max(chunk.startTime, latestEnd ?? chunk.startTime)
            guard chunk.endTime > start else { continue }
            duration += chunk.endTime.timeIntervalSince(start)
            latestEnd = chunk.endTime
        }

        return duration
    }
}
