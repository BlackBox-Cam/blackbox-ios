import Foundation
import Observation

@MainActor
@Observable
final class SessionMergeEntryViewModel {
    enum MergeSelectionMode: String, CaseIterable, Identifiable {
        case wholeSession
        case trimmedRange

        var id: String { rawValue }

        var title: String {
            switch self {
            case .wholeSession:
                return "Whole Session"
            case .trimmedRange:
                return "Trimmed Range"
            }
        }
    }

    private(set) var loadState: Loadable<Session> = .idle
    private(set) var errorMessage: String?
    private(set) var sessionDurationSeconds: Double = 0
    private(set) var chunks: [VideoChunk] = []

    var selectionMode: MergeSelectionMode = .wholeSession
    var startFraction: Double = 0
    var endFraction: Double = 1

    private let sessionId: String
    private let database: DatabaseManagerProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(sessionId: String, database: DatabaseManagerProtocol) {
        self.sessionId = sessionId
        self.database = database
    }

    var selectedCandidate: MergeCandidate? {
        guard case .loaded(let session) = loadState else { return nil }
        guard let sessionEndTime = resolvedSessionEndTime(for: session) else { return nil }

        switch selectionMode {
        case .wholeSession:
            return .rawSessionRange(
                RawSessionMergeSelection(
                    sessionId: session.id,
                    sessionStartTime: session.startTime,
                    sessionEndTime: sessionEndTime,
                    selectedStartTime: session.startTime,
                    selectedEndTime: sessionEndTime,
                    sourceChunkIds: chunks.map(\.id),
                    codec: chunks.first?.codec ?? "unknown",
                    resolution: chunks.first?.resolution ?? "unknown"
                )
            )
        case .trimmedRange:
            let selectedStart = sourceDate(for: selectedStartSeconds)
            let selectedEnd = sourceDate(for: selectedEndSeconds)
            return .rawSessionRange(
                RawSessionMergeSelection(
                    sessionId: session.id,
                    sessionStartTime: session.startTime,
                    sessionEndTime: sessionEndTime,
                    selectedStartTime: selectedStart,
                    selectedEndTime: selectedEnd,
                    sourceChunkIds: touchedChunks(in: selectedStart...selectedEnd).map(\.id),
                    codec: chunks.first?.codec ?? "unknown",
                    resolution: chunks.first?.resolution ?? "unknown"
                )
            )
        }
    }

    var selectedStartSeconds: Double {
        sessionDurationSeconds * startFraction
    }

    var selectedEndSeconds: Double {
        sessionDurationSeconds * endFraction
    }

    var formattedStartTime: String {
        format(seconds: selectedStartSeconds)
    }

    var formattedEndTime: String {
        format(seconds: selectedEndSeconds)
    }

    var formattedSelectedDuration: String {
        format(seconds: max(selectedEndSeconds - selectedStartSeconds, 0))
    }

    var selectedCandidateSummary: String {
        guard let selectedCandidate else { return "Candidate unavailable" }
        return "\(selectedCandidate.candidateKindTitle) • \(formattedSelectedDuration)"
    }

    func onAppear() {
        guard case .idle = loadState else { return }

        loadState = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                guard let session = try await database.fetchSession(id: sessionId) else {
                    loadState = .failed("Session not found")
                    return
                }

                let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
                guard !chunks.isEmpty else {
                    loadState = .failed("No chunks available for merge")
                    return
                }

                self.chunks = chunks.sorted { $0.startTime < $1.startTime }
                self.sessionDurationSeconds = max(totalDuration(from: self.chunks), 0)
                loadState = .loaded(session)
            } catch is CancellationError {
                return
            } catch {
                loadState = .failed(error.localizedDescription)
                errorMessage = error.localizedDescription
            }
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    private func totalDuration(from chunks: [VideoChunk]) -> Double {
        chunks.reduce(0) { partialResult, chunk in
            partialResult + max(chunk.endTime.timeIntervalSince(chunk.startTime), 0)
        }
    }

    private func sourceDate(for compositionOffsetSeconds: Double) -> Date {
        var remainingOffset = max(compositionOffsetSeconds, 0)

        for chunk in chunks {
            let chunkDuration = max(chunk.endTime.timeIntervalSince(chunk.startTime), 0)
            if remainingOffset <= chunkDuration {
                return chunk.startTime.addingTimeInterval(remainingOffset)
            }
            remainingOffset -= chunkDuration
        }

        return chunks.last?.endTime ?? .now
    }

    private func touchedChunks(in selectedRange: ClosedRange<Date>) -> [VideoChunk] {
        chunks.filter { chunk in
            selectedRange.lowerBound < chunk.endTime && selectedRange.upperBound > chunk.startTime
        }
    }

    private func resolvedSessionEndTime(for session: Session) -> Date? {
        session.endTime ?? chunks.last?.endTime
    }

    private func format(seconds: Double) -> String {
        let totalSeconds = max(Int(seconds.rounded(.down)), 0)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let remainingSeconds = totalSeconds % 60

        if hours > 0 {
            return "\(hours):\(twoDigits(minutes)):\(twoDigits(remainingSeconds))"
        }

        return "\(minutes):\(twoDigits(remainingSeconds))"
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }

    deinit {
        loadTask?.cancel()
    }
}
