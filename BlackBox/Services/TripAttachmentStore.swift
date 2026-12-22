internal import AVFoundation
import CoreLocation
import Foundation
import ImageIO

/// Attachment files are private app documents. Draft and saved records use the same stable file
/// so publishing a draft has a single durable SQLite transition.
nonisolated struct TripAttachmentStore: Sendable {
    enum StoreError: LocalizedError {
        case insufficientSpace
        case unusableFile

        var errorDescription: String? {
            switch self {
            case .insufficientSpace: "Free up some storage before capturing media."
            case .unusableFile: "The camera didn’t produce usable media."
            }
        }
    }

    static let didChange = Notification.Name("blackbox.tripAttachmentsDidChange")

    let database: DatabaseManagerProtocol
    private let sessionsRoot: URL
    private let storage: StorageServiceProtocol?

    init(
        database: DatabaseManagerProtocol,
        storage: StorageServiceProtocol? = nil,
        sessionsRoot: URL = .documentsDirectory.appending(path: "BlackBox/sessions", directoryHint: .isDirectory)
    ) {
        self.database = database
        self.storage = storage
        self.sessionsRoot = sessionsRoot
    }

    func file(for attachment: TripAttachment) -> URL {
        sessionsRoot.appending(path: attachment.sessionID, directoryHint: .isDirectory)
            .appending(path: "attachments", directoryHint: .isDirectory)
            .appending(path: "\(attachment.id.uuidString).\(attachment.kind.fileExtension)")
    }

    @concurrent
    func begin(sessionID: String, kind: TripAttachment.Kind) async throws -> TripAttachment {
        let available: Int64
        if let storage {
            available = try await storage.remainingManagedBytes()
        } else {
            let capacity = try URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            available = capacity.volumeAvailableCapacityForImportantUsage ?? 0
        }
        guard available > 100_000_000 else {
            throw StoreError.insufficientSpace
        }
        let attachment = TripAttachment(
            id: UUID(), sessionID: sessionID, kind: kind, capturedAt: nil, state: .capturing, placement: nil
        )
        try await database.reserveAttachment(attachment, directory: file(for: attachment).deletingLastPathComponent())
        return attachment
    }

    func stamp(_ attachment: TripAttachment, at timestamp: Date, fixes: [TripTraceFix]) async throws {
        try await database.stampAttachment(attachment, at: timestamp,
                                           placement: Self.capturePlacement(at: timestamp, fixes: fixes))
    }

    static func capturePlacement(at timestamp: Date, fixes: [TripTraceFix]) -> TripAttachment.Placement? {
        guard let fix = fixes.last(where: { fix in
            let age = timestamp.timeIntervalSince(fix.timestamp)
            return (0...10).contains(age) && (0...25).contains(fix.accuracyMetres) &&
                CLLocationCoordinate2DIsValid(.init(latitude: fix.latitude, longitude: fix.longitude))
        }) else { return nil }
        return .init(latitude: fix.latitude, longitude: fix.longitude, fixTime: fix.timestamp, origin: .capture)
    }

    @concurrent
    func finish(_ attachment: TripAttachment) async throws {
        guard await isUsable(attachment) else { throw StoreError.unusableFile }
        try await database.transitionAttachment(attachment, from: .capturing, to: .draft)
        NotificationCenter.default.post(name: Self.didChange, object: attachment.sessionID)
    }

    func save(_ attachment: TripAttachment) async throws {
        try await database.transitionAttachment(attachment, from: .draft, to: .saved)
        NotificationCenter.default.post(name: Self.didChange, object: attachment.sessionID)
    }

    func discard(_ attachment: TripAttachment) async throws {
        try await database.discardAttachment(attachment, file: file(for: attachment))
        NotificationCenter.default.post(name: Self.didChange, object: attachment.sessionID)
    }

    @concurrent
    func recover() async throws {
        for attachment in try await database.fetchAttachments(sessionID: nil) {
            try Task.checkCancellation()
            if attachment.state == .capturing {
                if attachment.capturedAt != nil, await isUsable(attachment) {
                    try await database.transitionAttachment(attachment, from: .capturing, to: .draft)
                } else {
                    try await discard(attachment)
                }
            } else if !FileManager.default.fileExists(atPath: file(for: attachment).path) {
                try await discard(attachment)
            }
        }
    }

    private func isUsable(_ attachment: TripAttachment) async -> Bool {
        let url = file(for: attachment)
        switch attachment.kind {
        case .photo:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
            return CGImageSourceGetStatus(source) == .statusComplete && CGImageSourceGetCount(source) > 0
        case .video:
            let asset = AVURLAsset(url: url)
            guard let duration = try? await asset.load(.duration), duration.seconds.isFinite, duration.seconds > 0,
                  let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty
            else { return false }
            return true
        }
    }
}
