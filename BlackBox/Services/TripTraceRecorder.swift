import CoreLocation
import Foundation
import OSLog

/// Bounded capture buffer. SQLite and encryption work run through the database service.
@MainActor
final class TripTraceRecorder {
    private static let flushInterval: Duration = .seconds(15)
    private static let bufferLimit = TripTraceBatch.maximumFixCount * 4

    private let sessionID: String
    private let database: DatabaseManagerProtocol
    private let logger = Logger(subsystem: "blackbox", category: "trip-trace")
    private var sampler: TripTraceSampler
    private var buffer: [TripTraceFix] = []
    private var pendingBatch: TripTraceBatch?
    private var sequence = 0
    private var isFinishing = false
    private var lostFixes = false
    private var nextUpdateSequence = 0
    private var retryAfter: ContinuousClock.Instant?
    private var updateTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var flushTask: Task<Void, Never>?

    init(sessionID: String, startedAt: Date, database: DatabaseManagerProtocol) {
        self.sessionID = sessionID
        self.database = database
        sampler = TripTraceSampler(startingAt: startedAt)
    }

    isolated deinit {
        updateTask?.cancel()
        timerTask?.cancel()
        flushTask?.cancel()
    }

    func start(updates: AsyncStream<LocationTraceUpdate>) {
        guard updateTask == nil, !isFinishing else { return }
        updateTask = Task { [weak self] in
            for await update in updates {
                guard !Task.isCancelled, let self else { return }
                self.receive(update, at: .now)
            }
        }
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.flushInterval)
                guard !Task.isCancelled, let self else { return }
                self.scheduleFlush()
            }
        }
    }

    func pause() {
        if let endpoint = sampler.retainEndpoint() {
            if buffer.count < Self.bufferLimit {
                buffer.append(endpoint)
            } else {
                lostFixes = true
            }
        }
        sampler.pause()
        scheduleFlush()
    }

    func resume(at time: Date) {
        sampler.resume(at: time)
    }

    /// Returns whether buffering or the final write left the persisted trace incomplete.
    func finish() async -> Bool {
        isFinishing = true
        updateTask?.cancel()
        timerTask?.cancel()
        let alreadyFlushing = flushTask != nil
        scheduleFlush()
        await flushTask?.value
        if alreadyFlushing && !buffer.isEmpty {
            scheduleFlush()
            await flushTask?.value
        }
        return lostFixes || !buffer.isEmpty
    }

    private func receive(_ update: LocationTraceUpdate, at receivedAt: Date) {
        guard !isFinishing else { return }
        if !sampler.isPaused, update.sequence != nextUpdateSequence {
            lostFixes = true
            sampler.noteGap()
        }
        nextUpdateSequence = update.sequence + 1

        for location in update.locations {
            if let sample = sampler.accept(location, receivedAt: receivedAt) {
                guard buffer.count < Self.bufferLimit else {
                    lostFixes = true
                    sampler.noteGap()
                    break
                }
                buffer.append(sample)
            }
        }
        if buffer.count >= TripTraceBatch.maximumFixCount {
            scheduleFlush()
        }
    }

    private func scheduleFlush() {
        guard flushTask == nil, !buffer.isEmpty,
              isFinishing || (retryAfter.map { $0 <= .now } ?? true)
        else { return }
        flushTask = Task { [weak self] in
            await self?.writePendingBatches()
        }
    }

    private func writePendingBatches() async {
        defer { flushTask = nil }
        while !Task.isCancelled, !buffer.isEmpty {
            let batch = pendingBatch ?? TripTraceBatch(
                sessionID: sessionID, sequence: sequence,
                fixes: Array(buffer.prefix(TripTraceBatch.maximumFixCount))
            )
            pendingBatch = batch
            do {
                try await database.saveTraceBatch(batch)
                buffer.removeFirst(batch.fixes.count)
                pendingBatch = nil
                sequence += 1
                retryAfter = nil
            } catch {
                // Keep the same batch and sequence for the next flush. Location data stays in memory.
                retryAfter = .now.advanced(by: Self.flushInterval)
                logger.error("Could not persist a trip trace batch.")
                return
            }
        }
    }
}
