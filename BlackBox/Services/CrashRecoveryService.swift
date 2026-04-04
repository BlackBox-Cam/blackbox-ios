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
        let chunks: [VideoChunk]
        do {
            chunks = try await database.fetchVideoChunks(sessionId: session.id)
        } catch {
            logger.error("Crash recovery: failed to fetch chunks for session \(session.id, privacy: .public): \(String(describing: error), privacy: .public)")
            return
        }

        let totalBytes = chunks.reduce(into: Int64(0)) { partial, chunk in
            partial += chunk.fileSizeBytes
        }

        let recoveredEndTime = chunks.map(\.endTime).max() ?? session.endTime ?? .now

        var updated = session
        updated.status = "completed"
        updated.endTime = recoveredEndTime
        updated.totalFileSizeBytes = totalBytes

        do {
            try await database.saveSession(updated)
            logger.notice("Recovered session \(session.id, privacy: .public) (\(chunks.count, privacy: .public) chunks, \(totalBytes, privacy: .public) bytes)")
        } catch {
            logger.error("Crash recovery: failed to save recovered session \(session.id, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }
}
