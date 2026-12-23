internal import AVFoundation
import Foundation
import ImageIO
import Observation

@MainActor
@Observable
final class TripAttachmentReviewModel {
    private(set) var attachments: [TripAttachment] = []
    private(set) var error: String?

    let store: TripAttachmentStore
    let sessionID: String

    init(sessionID: String, store: TripAttachmentStore) {
        self.sessionID = sessionID
        self.store = store
    }

    func load() async {
        do {
            let results = try await store.database.fetchAttachments(sessionID: sessionID)
            try Task.checkCancellation()
            attachments = results
                .filter { $0.state != .capturing }
                .sorted { ($0.capturedAt ?? .distantFuture) < ($1.capturedAt ?? .distantFuture) }
            error = nil
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }

    func resolve(_ item: TripAttachment, save: Bool) async -> Bool {
        do {
            if save { try await store.save(item) }
            else { try await store.discard(item) }
            await load()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func place(_ item: TripAttachment, at fix: RecordedRoute.Fix) async -> Bool {
        do {
            let placement = TripAttachment.Placement(
                latitude: fix.latitude, longitude: fix.longitude, fixTime: fix.timestamp, origin: .manual
            )
            try await store.database.placeAttachment(item, placement: placement)
            await load()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func shareItem(_ attachment: TripAttachment) async -> ShareConfirmationItem {
        let url = store.file(for: attachment)
        var duration: Double = 0
        var audio = false
        if attachment.kind == .video {
            let asset = AVURLAsset(url: url)
            duration = (try? await asset.load(.duration).seconds) ?? 0
            audio = (try? await asset.loadTracks(withMediaType: .audio).isEmpty) == false
        }
        return ShareConfirmationItem(
            source: .file(url),
            fileName: attachment.kind == .photo ? "Trip photo.jpg" : "Trip video.mov",
            durationSeconds: duration.isFinite ? duration : 0,
            fileSizeBytes: Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0),
            audioIncluded: audio,
            attachmentKind: attachment.kind
        )
    }

    @concurrent
    nonisolated static func photoThumbnail(from url: URL, maxPixels: Int) async -> CGImage? {
        guard let image = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ]
        return CGImageSourceCreateThumbnailAtIndex(image, 0, options as CFDictionary)
    }
}
