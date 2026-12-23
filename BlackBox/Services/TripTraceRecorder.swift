import CoreLocation
import Foundation
import OSLog
import Observation

/// Bounded capture buffer. SQLite and encryption work run through the database service.
@MainActor
@Observable
final class TripTraceRecorder {
    private static let flushInterval: Duration = .seconds(15)
    private static let bufferLimit = TripTraceBatch.maximumFixCount * 4

    private let sessionID: String
    private let database: DatabaseManagerProtocol
    private let logger = Logger(subsystem: "blackbox", category: "trip-trace")
    private var sampler: TripTraceSampler
    private(set) var displayFixes: [TripTraceFix]?
    private var buffer: [TripTraceFix] = []
    private var pendingBatch: TripTraceBatch?
    private var sequence = 0
    private var isFinishing = false
    private var incompleteCoverage = false
    private var liveDistance = TripDistanceAccumulator()
    @ObservationIgnored private var committedDistance = TripDistanceAccumulator()

    var distance: TripDistance { liveDistance.result(isIncomplete: incompleteCoverage) }
    var latestAcceptedFix: TripTraceFix? { liveDistance.lastFix }
    private var nextUpdateSequence = 0
    private var retryAfter: ContinuousClock.Instant?
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var flushTask: Task<Void, Never>?

    init(sessionID: String, startedAt: Date, database: DatabaseManagerProtocol, showsLiveRoute: Bool = false) {
        self.sessionID = sessionID
        self.database = database
        displayFixes = showsLiveRoute ? [] : nil
        sampler = TripTraceSampler(startingAt: startedAt)
    }

    init(recovering trip: RecoveredStopTrip, database: DatabaseManagerProtocol, showsLiveRoute: Bool = false) {
        self.sessionID = trip.session.id
        self.database = database
        let start = trip.session.lastRecordedAt ?? trip.session.startTime
        sampler = TripTraceSampler(startingAt: start, recoveringFrom: true)
        incompleteCoverage = true
        for batch in trip.batches {
            for fix in batch.fixes {
                committedDistance.append(fix)
            }
        }
        liveDistance = committedDistance
        sequence = (trip.batches.map(\.sequence).max() ?? -1) + 1
        if showsLiveRoute {
            displayFixes = Array(trip.batches.suffix(8).flatMap(\.fixes).suffix(240))
        }
    }

    isolated deinit {
        updateTask?.cancel()
        timerTask?.cancel()
        flushTask?.cancel()
    }

    func start(
        updates: AsyncStream<LocationTraceUpdate>,
        onTrustedFix: (@MainActor (TripTraceFix) async -> Void)? = nil
    ) {
        guard updateTask == nil, !isFinishing else { return }
        updateTask = Task { [weak self] in
            for await update in updates {
                guard !Task.isCancelled, let self else { return }
                await self.receive(update, at: .now, onTrustedFix: onTrustedFix)
            }
        }
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.flushInterval)
                guard !Task.isCancelled, let self else { return }
                if self.sampler.hasUnresolvedCoverage(at: .now) {
                    self.incompleteCoverage = true
                }
                self.scheduleFlush()
            }
        }
    }

    func pause(at time: Date = .now) {
        if sampler.hasUnresolvedCoverage(at: time) {
            incompleteCoverage = true
        }
        if let endpoint = sampler.retainEndpoint() {
            append(endpoint)
        }
        sampler.pause()
        scheduleFlush()
    }

    func resume(at time: Date) {
        sampler.resume(at: time)
    }

    /// Returns the result for fixes that reached durable storage.
    func finish() async -> (distance: TripDistance, incomplete: Bool) {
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
        let incomplete = incompleteCoverage || !buffer.isEmpty
        return (committedDistance.result(isIncomplete: incomplete), incomplete)
    }

    private func receive(
        _ update: LocationTraceUpdate, at receivedAt: Date,
        onTrustedFix: (@MainActor (TripTraceFix) async -> Void)?
    ) async {
        guard !isFinishing else { return }
        if !sampler.isPaused, update.sequence != nextUpdateSequence {
            incompleteCoverage = true
            sampler.noteGap()
        }
        nextUpdateSequence = update.sequence + 1

        updates: for location in update.locations {
            guard !isFinishing, !sampler.isPaused else { break }
            let samples = sampler.accept(location, receivedAt: receivedAt)
            for sample in samples {
                guard append(sample) else { break updates }
            }
            if let onTrustedFix, let fix = sampler.latestTrustedFix, fix.timestamp == location.timestamp {
                await onTrustedFix(fix)
            }
        }
        if buffer.count >= TripTraceBatch.maximumFixCount {
            scheduleFlush()
        }
    }

    @discardableResult
    private func append(_ sample: TripTraceFix) -> Bool {
        guard buffer.count < Self.bufferLimit else {
            incompleteCoverage = true
            sampler.noteGap()
            return false
        }
        buffer.append(sample)
        liveDistance.append(sample)
        if let count = displayFixes?.count {
            if count == 240 { displayFixes?.removeFirst() }
            displayFixes?.append(sample)
        }
        return true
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
                for fix in batch.fixes {
                    committedDistance.append(fix)
                }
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
