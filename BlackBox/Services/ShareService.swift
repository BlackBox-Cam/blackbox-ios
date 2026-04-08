import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class ShareService {
    fileprivate var pendingRequest: ShareRequest?

    enum ShareServiceError: LocalizedError {
        case sessionNotFound
        case noVideoChunks

        var errorDescription: String? {
            switch self {
            case .sessionNotFound:
                return "The session could not be found for sharing."
            case .noVideoChunks:
                return "This session has no video chunks to share."
            }
        }
    }

    func share(fileURL: URL) {
        pendingRequest = .share(fileURL)
    }

    func exportToFiles(fileURL: URL) {
        pendingRequest = .export(fileURL)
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
        share(fileURL: fileURL)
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
        exportToFiles(fileURL: fileURL)
    }

    private func resolvedFileURL(
        for item: ShareConfirmationItem,
        database: DatabaseManagerProtocol,
        videoEditorService: VideoEditorService
    ) async throws -> URL {
        switch item.source {
        case .file(let url):
            return url
        case .session(let sessionId):
            guard let session = try await database.fetchSession(id: sessionId) else {
                throw ShareServiceError.sessionNotFound
            }

            let chunks = try await database.fetchVideoChunks(sessionId: sessionId)
            guard !chunks.isEmpty else {
                throw ShareServiceError.noVideoChunks
            }

            if chunks.count == 1, let chunk = chunks.first {
                return URL(fileURLWithPath: chunk.filePath)
            }

            let inputURLs = chunks.map { URL(fileURLWithPath: $0.filePath) }
            let requiresReencode = Set(chunks.map(\.codec)).count > 1 || Set(chunks.map(\.resolution)).count > 1
            let outputURL = shareExportURL(for: session)
            try await videoEditorService.exportMergedFile(
                inputURLs: inputURLs,
                outputURL: outputURL,
                requiresReencode: requiresReencode,
                progressHandler: { _ in }
            )
            return outputURL
        }
    }

    private func shareExportURL(for session: Session) -> URL {
        let safeStem = session.startTime.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacing(":", with: "-")
        let directory = URL.temporaryDirectory
            .appending(path: "BlackBoxShares", directoryHint: .isDirectory)

        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "Session-\(safeStem)-\(session.id).mp4")
    }
}

enum ShareRequest: Equatable {
    case share(URL)
    case export(URL)
}

struct SharePresenterView: UIViewControllerRepresentable {
    let shareService: ShareService

    func makeUIViewController(context: Context) -> SharePresenterHostViewController {
        let controller = SharePresenterHostViewController()
        context.coordinator.hostViewController = controller
        return controller
    }

    func updateUIViewController(_ uiViewController: SharePresenterHostViewController, context: Context) {
        context.coordinator.hostViewController = uiViewController

        guard uiViewController.presentedViewController == nil,
              let request = shareService.pendingRequest
        else {
            return
        }

        switch request {
        case .share(let fileURL):
            let activityController = UIActivityViewController(
                activityItems: [fileURL],
                applicationActivities: nil
            )
            configurePopover(for: activityController, in: uiViewController)
            uiViewController.present(activityController, animated: true)
        case .export(let fileURL):
            let documentPicker = UIDocumentPickerViewController(forExporting: [fileURL])
            documentPicker.delegate = context.coordinator
            configurePopover(for: documentPicker, in: uiViewController)
            uiViewController.present(documentPicker, animated: true)
        }

        shareService.pendingRequest = nil
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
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

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        weak var hostViewController: SharePresenterHostViewController?

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            hostViewController?.dismiss(animated: true)
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            hostViewController?.dismiss(animated: true)
        }
    }
}

@MainActor
final class SharePresenterHostViewController: UIViewController {
    override func loadView() {
        view = UIView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
    }
}
