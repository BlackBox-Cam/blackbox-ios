import Foundation
import Observation

@MainActor
@Observable
final class TripBookmarkReviewModel {
    private(set) var bookmarks: [TripBookmark] = []
    private(set) var suggestions: [TripIncidentSuggestion] = []
    private(set) var resolvingSuggestion: UUID?
    private var footageByRole: [[Range<Date>]] = []
    private var loadRevision = 0
    var error: String?
    private let database: DatabaseManagerProtocol

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    func load(sessionID: String) async {
        loadRevision += 1
        let revision = loadRevision
        suggestions = []
        footageByRole = []
        do {
            let saved = try await database.fetchBookmarks(sessionID: sessionID)
            guard !Task.isCancelled, revision == loadRevision else { return }
            bookmarks = saved
        } catch {
            if !Task.isCancelled, revision == loadRevision { self.error = "Couldn’t load marked moments." }
        }
        guard IncidentPilot.isEnabled, !Task.isCancelled, revision == loadRevision else { return }
        do {
            let pending = try await database.fetchIncidentSuggestions(sessionID: sessionID)
            guard !pending.isEmpty, !Task.isCancelled, revision == loadRevision else { return }
            let chunks = (try? await database.fetchVideoChunks(sessionId: sessionID)) ?? []
            guard !Task.isCancelled, revision == loadRevision else { return }
            footageByRole = Dictionary(grouping: chunks, by: \.role).values.map { role in
                role.compactMap { chunk in
                    guard chunk.endTime > chunk.startTime,
                          MediaPathResolver.resolveChunkURL(for: chunk) != nil else { return nil }
                    let end = chunk.playableDuration.map {
                        min(chunk.endTime, chunk.startTime.addingTimeInterval($0))
                    } ?? chunk.endTime
                    guard end > chunk.startTime else { return nil }
                    return chunk.startTime..<end
                }
            }
            suggestions = pending
        } catch {
            if !Task.isCancelled, revision == loadRevision { self.error = "Couldn’t load suggested moments." }
        }
    }

    func footage(for suggestion: TripIncidentSuggestion) -> TripIncidentSuggestion.Footage {
        let grades = footageByRole.map { suggestion.footage(in: $0) }
        if grades.contains(.complete) { return .complete }
        return grades.contains(.partial) ? .partial : .unavailable
    }

    func resolve(_ suggestion: TripIncidentSuggestion, keep: Bool) async {
        guard resolvingSuggestion == nil else { return }
        resolvingSuggestion = suggestion.id
        defer { resolvingSuggestion = nil }
        let revision = loadRevision
        do {
            try await database.resolveIncidentSuggestion(suggestion, keep: keep)
            guard revision == loadRevision else { return }
            suggestions.removeAll { $0.id == suggestion.id }
            if keep {
                let saved = try await database.fetchBookmarks(sessionID: suggestion.sessionID)
                if revision == loadRevision { bookmarks = saved }
            }
        } catch {
            self.error = "Couldn’t update the suggested moment."
        }
    }

    func delete(_ bookmark: TripBookmark) async {
        do {
            try await database.deleteBookmark(bookmark)
            bookmarks.removeAll { $0.id == bookmark.id }
        } catch {
            self.error = "Couldn’t delete moment."
        }
    }
}
