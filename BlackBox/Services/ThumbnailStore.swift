import Foundation
import Observation
import UIKit

/// Thumbnails for drives (History rows, the share sheet), made from a frame of each drive's
/// first video file and cached on disk, so each is generated once. Also makes in-memory
/// thumbnails for shared clip files.
@MainActor
@Observable
final class ThumbnailStore {
    private(set) var imagesBySessionID: [String: UIImage] = [:]
    private(set) var imagesByFileURL: [URL: UIImage] = [:]

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol

    @ObservationIgnored private var sessionIDsInFlight: Set<String> = []
    /// Drives with no usable video; not retried until the app restarts.
    @ObservationIgnored private var sessionIDsWithoutFootage: Set<String> = []

    init(database: DatabaseManagerProtocol, storageService: StorageServiceProtocol) {
        self.database = database
        self.storageService = storageService
    }

    func thumbnail(forSession sessionId: String) -> UIImage? {
        imagesBySessionID[sessionId]
    }

    func thumbnail(for source: ShareSource) -> UIImage? {
        switch source {
        case .session(let sessionId): imagesBySessionID[sessionId]
        case .cameraView, .tripExport: nil
        case .file(let url): imagesByFileURL[url]
        }
    }

    func loadThumbnail(for source: ShareSource) async {
        switch source {
        case .session(let sessionId):
            await loadThumbnail(forSession: sessionId)
        case .cameraView, .tripExport:
            return
        case .file(let url):
            guard imagesByFileURL[url] == nil,
                  let data = try? await VideoFrameGenerator.jpegData(from: url)
            else { return }
            imagesByFileURL[url] = UIImage(data: data)
        }
    }

    /// Loads the cached thumbnail, or makes one. Safe to call repeatedly.
    func loadThumbnail(forSession sessionId: String) async {
        guard imagesBySessionID[sessionId] == nil,
              !sessionIDsInFlight.contains(sessionId),
              !sessionIDsWithoutFootage.contains(sessionId)
        else { return }

        sessionIDsInFlight.insert(sessionId)
        defer { sessionIDsInFlight.remove(sessionId) }

        do {
            if let data = try await storageService.fetchSessionThumbnailData(sessionId: sessionId),
               let image = UIImage(data: data) {
                imagesBySessionID[sessionId] = image
                return
            }

            let chunks = try await database.fetchVideoChunks(sessionId: sessionId, role: nil)
            let preferred = chunks.filter { $0.role == .rear || $0.role == .single }
            let urls = MediaPathResolver.resolveChunkURLs(for: preferred.isEmpty ? chunks : preferred)
            guard let url = urls.first ?? MediaPathResolver.resolveChunkURLs(for: chunks).first else {
                sessionIDsWithoutFootage.insert(sessionId)
                return
            }

            let data = try await VideoFrameGenerator.jpegData(from: url)
            try await storageService.saveSessionThumbnailData(data, sessionId: sessionId)
            imagesBySessionID[sessionId] = UIImage(data: data)
        } catch {
            // A drive still being written or a damaged file: keep the placeholder.
        }
    }

    /// Drops a deleted drive's image from memory; the file goes with `deleteSessionData`.
    func forget(sessionId: String) {
        imagesBySessionID.removeValue(forKey: sessionId)
    }
}
