import Observation
internal import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class ShareService {
    @ObservationIgnored private var activeExportDelegates: [ObjectIdentifier: DocumentPickerCleanupDelegate] = [:]

    enum ShareServiceError: LocalizedError {
        case sessionNotFound
        case noVideoChunks
        case missingSessionFiles
        case missingFile
        case missingPresentationContext

        var errorDescription: String? {
            switch self {
            case .sessionNotFound:
                return "The session could not be found for sharing."
            case .noVideoChunks:
                return "This session has no video chunks to share."
            case .missingSessionFiles:
                return "This session’s recording files are no longer available for sharing."
            case .missingFile:
                return "This file is no longer available for sharing."
            case .missingPresentationContext:
                return "Unable to present the share sheet right now."
            }
        }
    }

    private func share(fileURL: URL) async throws {
        await Task.yield()
        let asset = PresentationAsset(
            fileURL: resolvedPresentationURL(for: fileURL),
            cleanupURLs: cleanupURLs(for: fileURL)
        )

        do {
            try Task.checkCancellation()
            try present(.share(asset))
        } catch {
            cleanup(asset.cleanupURLs)
            throw error
        }
    }

    private func exportToFiles(fileURL: URL) async throws {
        await Task.yield()
        let asset = PresentationAsset(
            fileURL: resolvedPresentationURL(for: fileURL),
            cleanupURLs: cleanupURLs(for: fileURL)
        )

        do {
            try Task.checkCancellation()
            try present(.export(asset))
        } catch {
            cleanup(asset.cleanupURLs)
            throw error
        }
    }

    /// Shares a file its caller already made in the share directory, such as a trip export
    /// prepared inside the Share trip sheet. The file is removed once sharing finishes.
    func share(preparedFile url: URL) async throws {
        try await share(fileURL: url)
    }

    func share(
        item: ShareConfirmationItem,
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService
    ) async throws {
        let fileURL = try await resolvedFileURL(
            for: item,
            database: database,
            videoEditorService: videoEditorService
        )
        try await share(fileURL: fileURL)
    }

    func exportToFiles(
        item: ShareConfirmationItem,
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService
    ) async throws {
        let fileURL = try await resolvedFileURL(
            for: item,
            database: database,
            videoEditorService: videoEditorService
        )
        try await exportToFiles(fileURL: fileURL)
    }

    private func resolvedFileURL(
        for item: ShareConfirmationItem,
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService
    ) async throws -> URL {
        switch item.source {
        case .tripExport(let request):
            return try await TripExportService(database: database).file(for: request)
        case .file(let url):
            guard let resolvedURL = MediaPathResolver.resolveClipURL(from: url) else {
                throw ShareServiceError.missingFile
            }
            return resolvedURL
        case .session(let sessionId):
            return try await shareSession(sessionId, role: .single, database: database, videoEditorService: videoEditorService)
        case .cameraView(let sessionId, let role):
            return try await shareSession(sessionId, role: role, database: database, videoEditorService: videoEditorService)
        }
    }

    private func shareSession(
        _ sessionId: String, role: TripVideoRole,
        database: DatabaseManagerProtocol, videoEditorService: VideoEditorService
    ) async throws -> URL {
        guard let session = try await database.fetchSession(id: sessionId) else {
            throw ShareServiceError.sessionNotFound
        }
        if role == .combined {
            let outputs = try await database.fetchTripVideoOutputs(sessionID: sessionId)
            guard let output = outputs.first(where: { $0.role == .combined }),
                  let url = MediaPathResolver.resolveTripVideoOutputURL(for: output)
            else { throw ShareServiceError.missingFile }
            return url
        }

        let chunks = try await database.fetchVideoChunks(sessionId: sessionId, role: role)
        guard !chunks.isEmpty else { throw ShareServiceError.noVideoChunks }
        let resolvedChunkURLs = try resolveChunkURLs(for: chunks)
        if resolvedChunkURLs.count == 1, let chunkURL = resolvedChunkURLs.first {
            return chunkURL
        }

        let requiresReencode = Set(chunks.map(\.codec)).count > 1 || Set(chunks.map(\.resolution)).count > 1
        let outputURL = shareExportURL(for: session, role: role)
        do {
            try await videoEditorService.exportMergedFile(
                inputURLs: resolvedChunkURLs, outputURL: outputURL,
                requiresReencode: requiresReencode, progressHandler: { _ in }
            )
        } catch {
            cleanup([outputURL])
            throw error
        }
        return outputURL
    }

    private func resolveChunkURLs(for chunks: [VideoChunk]) throws -> [URL] {
        let resolvedURLs = MediaPathResolver.resolveChunkURLs(
            for: chunks.sorted { $0.startTime < $1.startTime }
        )

        guard !resolvedURLs.isEmpty else {
            throw ShareServiceError.missingSessionFiles
        }

        return resolvedURLs
    }

    private func resolvedPresentationURL(for fileURL: URL) -> URL {
        guard let resolvedUrl = MediaPathResolver.resolveClipURL(from: fileURL) else {
            return fileURL
        }
        
        return resolvedUrl
    }

    private func shareExportURL(for session: Session, role: TripVideoRole) -> URL {
        let safeStem = session.startTime.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacing(":", with: "-")
        let directory = TemporaryShareFiles.directory()

        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "Session-\(safeStem)-\(role.rawValue)-\(UUID().uuidString).mp4")
    }

    private func present(_ request: ShareRequest) throws {
        guard let presentingViewController = topViewController() else {
            throw ShareServiceError.missingPresentationContext
        }
        


        switch request {
        case .share(let asset):
            let activityItems: [Any]
            if asset.fileURL.pathExtension.lowercased() == "gpx" {
                activityItems = [asset.fileURL]
            } else {
                let itemProvider = NSItemProvider()
                itemProvider.suggestedName = asset.fileURL.deletingPathExtension().lastPathComponent
                let type = UTType(filenameExtension: asset.fileURL.pathExtension) ?? .data
                itemProvider.registerFileRepresentation(
                    forTypeIdentifier: type.identifier,
                    fileOptions: [],
                    visibility: .all
                ) { completion in
                    completion(asset.fileURL, false, nil)
                    return nil
                }
                activityItems = [itemProvider]
            }

            let activityController = UIActivityViewController(
                activityItems: activityItems,
                applicationActivities: nil
            )
            activityController.completionWithItemsHandler = { [weak self] _, _, _, _ in
                Task { @MainActor [weak self] in
                    self?.cleanup(asset.cleanupURLs)
                }
            }
            configurePopover(for: activityController, in: presentingViewController)
            presentingViewController.present(activityController, animated: true)
        case .export(let asset):
            let documentPicker = UIDocumentPickerViewController(forExporting: [asset.fileURL])
            let delegate = DocumentPickerCleanupDelegate { [weak self] in
                Task { @MainActor [weak self] in
                    self?.cleanup(asset.cleanupURLs)
                    self?.activeExportDelegates.removeValue(forKey: ObjectIdentifier(documentPicker))
                }
            }
            documentPicker.delegate = delegate
            activeExportDelegates[ObjectIdentifier(documentPicker)] = delegate
            configurePopover(for: documentPicker, in: presentingViewController)
            presentingViewController.present(documentPicker, animated: true)
        }
    }

    private func cleanupURLs(for fileURL: URL) -> [URL] {
        let shareDirectory = TemporaryShareFiles.directory()
        let standardizedURL = fileURL.standardizedFileURL

        guard standardizedURL.deletingLastPathComponent() == shareDirectory else {
            return []
        }

        return [standardizedURL]
    }

    private func cleanup(_ urls: [URL]) {
        let fileManager = FileManager.default
        for url in urls {
            guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else { continue }
            try? fileManager.removeItem(at: url)
        }
    }

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }

        let keyWindow = scenes
            .flatMap(\.windows)
            .first { $0.isKeyWindow }

        var topController = keyWindow?.rootViewController
        while let presentedViewController = topController?.presentedViewController, presentedViewController.view.window != nil,
              !presentedViewController.isBeingDismissed{
            topController = presentedViewController
        }

        return topController
    }

    private func configurePopover(
        for viewController: UIViewController,
        in presentingViewController: UIViewController
    ) {
        guard let popoverPresentationController = viewController.popoverPresentationController else {
            return
        }

        popoverPresentationController.sourceView = presentingViewController.view
        popoverPresentationController.sourceRect = CGRect(
            x: presentingViewController.view.bounds.midX,
            y: presentingViewController.view.bounds.midY,
            width: 1,
            height: 1
        )
        popoverPresentationController.permittedArrowDirections = []
    }

}

enum ShareRequest: Equatable {
    case share(PresentationAsset)
    case export(PresentationAsset)
}

struct PresentationAsset: Equatable {
    let fileURL: URL
    let cleanupURLs: [URL]
}

struct SharePresenterView: UIViewControllerRepresentable {
    @Bindable var shareService: ShareService

    func makeUIViewController(context: Context) -> SharePresenterHostViewController {
        SharePresenterHostViewController()
    }

    func updateUIViewController(_ uiViewController: SharePresenterHostViewController, context: Context) {}
}

@MainActor
final class SharePresenterHostViewController: UIViewController {
    override func loadView() {
        view = UIView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
    }
}

@MainActor
private final class DocumentPickerCleanupDelegate: NSObject, UIDocumentPickerDelegate {
    private let onFinish: () -> Void
    private var hasFinished = false

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finishIfNeeded()
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finishIfNeeded()
    }

    private func finishIfNeeded() {
        guard !hasFinished else { return }
        hasFinished = true
        onFinish()
    }
}
