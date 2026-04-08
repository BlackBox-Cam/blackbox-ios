import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class ShareService {
    fileprivate var pendingRequest: ShareRequest?

    func share(fileURL: URL) {
        pendingRequest = .share(fileURL)
    }

    func exportToFiles(fileURL: URL) {
        pendingRequest = .export(fileURL)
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
