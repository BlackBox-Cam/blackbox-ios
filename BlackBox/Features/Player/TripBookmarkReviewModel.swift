import Foundation
import Observation

@MainActor
@Observable
final class TripBookmarkReviewModel {
    private(set) var bookmarks: [TripBookmark] = []
    var error: String?
    private let database: DatabaseManagerProtocol

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    func load(sessionID: String) async {
        do {
            let saved = try await database.fetchBookmarks(sessionID: sessionID)
            if !Task.isCancelled { bookmarks = saved }
        } catch {
            if !Task.isCancelled { self.error = "Couldn’t load marked moments." }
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
