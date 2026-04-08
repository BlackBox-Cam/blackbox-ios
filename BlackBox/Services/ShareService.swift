import Observation
import AVFoundation
import SwiftUI
import UIKit

@MainActor
@Observable
final class ShareService {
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
        try present(.share(resolvedPresentationURL(for: fileURL)))
    }

    private func exportToFiles(fileURL: URL) async throws {
        await Task.yield()
        try present(.export(resolvedPresentationURL(for: fileURL)))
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
        case .file(let url):
            guard let resolvedURL = MediaPathResolver.resolveClipURL(from: url) else {
                throw ShareServiceError.missingFile
            }
            return resolvedURL
        case .session(let sessionId):
            guard let session = try await database.fetchSession(id: sessionId) else {
                throw ShareServiceError.sessionNotFound
            }

            let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
            guard !chunks.isEmpty else {
                throw ShareServiceError.noVideoChunks
            }

            let resolvedChunkURLs = try resolveChunkURLs(for: chunks)

            if resolvedChunkURLs.count == 1, let chunkURL = resolvedChunkURLs.first {
                return chunkURL
            }

            let requiresReencode = Set(chunks.map(\.codec)).count > 1 || Set(chunks.map(\.resolution)).count > 1
            let outputURL = shareExportURL(for: session)
            try await videoEditorService.exportMergedFile(
                inputURLs: resolvedChunkURLs,
                outputURL: outputURL,
                requiresReencode: requiresReencode,
                progressHandler: { _ in }
            )
            return outputURL
        }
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

    private func shareExportURL(for session: Session) -> URL {
        let safeStem = session.startTime.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacing(":", with: "-")
        let directory = URL.temporaryDirectory
            .appending(path: "BlackBoxShares", directoryHint: .isDirectory)

        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "Session-\(safeStem)-\(session.id).mp4")
    }

    private func present(_ request: ShareRequest) throws {
        guard let presentingViewController = topViewController() else {
            throw ShareServiceError.missingPresentationContext
        }
        


        switch request {
        case .share(let fileURL):
            let itemProvider = NSItemProvider()
            itemProvider.suggestedName = fileURL.deletingPathExtension().lastPathComponent
            itemProvider.registerFileRepresentation(
                forTypeIdentifier: UTType.mpeg4Movie.identifier,
                fileOptions: [],
                visibility: .all
            ) { completion in
                completion(fileURL, false, nil)
                return nil
            }

            let activityController = UIActivityViewController(
                activityItems: [itemProvider],
                applicationActivities: nil
            )
            configurePopover(for: activityController, in: presentingViewController)
            presentingViewController.present(activityController, animated: true)
        case .export(let fileURL):
            let documentPicker = UIDocumentPickerViewController(forExporting: [fileURL])
            configurePopover(for: documentPicker, in: presentingViewController)
            presentingViewController.present(documentPicker, animated: true)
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
    case share(URL)
    case export(URL)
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
