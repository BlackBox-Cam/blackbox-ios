import Foundation
import OSLog

struct CrashRecoveryService: Sendable {
    private let database: DatabaseManagerProtocol
    private let logger = Logger(subsystem: "blackbox", category: "crash-recovery")

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    @discardableResult
    func recoverIfNeeded() async -> RecoveredStopTrip? {
        let sessions: [Session]
        do {
            sessions = try await database.fetchAllSessions()
        } catch {
            logger.error("Crash recovery: failed to fetch sessions: \(String(describing: error), privacy: .public)")
            return nil
        }

        let candidates = sessions.filter { $0.status == "active" || $0.status == "paused" }
            .sorted { $0.startTime > $1.startTime }
        var restored: RecoveredStopTrip?
        for session in candidates {
            let recovered = await recoverSession(session, allowRestore: restored == nil)
            if restored == nil { restored = recovered }
        }
        return restored
    }

    private func recoverSession(_ session: Session, allowRestore: Bool) async -> RecoveredStopTrip? {
        do {
            let chunks: [VideoChunk] = switch session.recordingMode {
            case .video: try await database.fetchVideoChunks(sessionId: session.id, role: nil)
            case .noMedia: []
            }
            let lastCheckpoint = try await database.fetchLocationPoints(sessionId: session.id)
                .last?.timestamp
            let trace = try await database.fetchTraceDistance(sessionID: session.id)
            let visits: [TripStopVisit]
            do {
                visits = try await database.fetchStopVisits(sessionID: session.id)
            } catch {
                logger.error("Could not recover stop visit state for \(session.id, privacy: .public).")
                visits = []
            }
            let lastVisitEvidence = visits.flatMap { visit in
                [visit.arrivalTime, visit.departure, visit.resumedAt, visit.endedAt].compactMap { $0 }
            }.max()
            let latestEvidence = [
                session.startTime,
                session.lastRecordedAt,
                session.endTime,
                lastCheckpoint,
                trace.lastFix?.timestamp,
                chunks.map(\.endTime).max(),
                lastVisitEvidence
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

            let addedStops = visits.contains(where: \.isOpen)
                ? ((try? await database.fetchAddedStops(sessionID: session.id)) ?? []) : []
            if allowRestore, visits.contains(where: \.isOpen),
               let plan = try? await database.fetchPlan(sessionID: session.id),
               let batches = try? await database.fetchTraceBatches(sessionID: session.id),
               visits.contains(where: { visit in
                   visit.isOpen && (plan.stops.contains { $0.id == visit.id } || addedStops.contains { $0.id == visit.id })
               }) {
                updated.status = "paused"
                updated.stopReason = nil
                updated.endTime = nil
                updated.lastRecordedAt = latestEvidence
                updated.traceIncomplete = true
                try await database.saveSession(updated)
                return RecoveredStopTrip(
                    session: updated, plan: plan, visits: visits, chunks: chunks, batches: batches, addedStops: addedStops
                )
            }

            try await database.saveSession(updated)
            logger.notice("Recovered session \(session.id, privacy: .public) (\(chunks.count, privacy: .public) chunks, \(updated.recordingMode.rawValue, privacy: .public))")
        } catch {
            logger.error("Crash recovery: failed to recover session \(session.id, privacy: .public): \(String(describing: error), privacy: .public)")
        }
        return nil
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
