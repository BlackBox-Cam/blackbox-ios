import SwiftUI
import UIKit

/// Reports which way the interface faces. SwiftUI's safe-area insets are the same on both
/// sides in landscape, so this is how a screen tells which side the camera cutout is on:
/// in `.landscapeLeft` it's on the right, in `.landscapeRight` on the left.
///
/// Usage: `.background { InterfaceOrientationReader(orientation: $orientation) }`
struct InterfaceOrientationReader: UIViewRepresentable {
    @Binding var orientation: UIInterfaceOrientation

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.isUserInteractionEnabled = false
        view.onChange = { orientation = $0 }
        return view
    }

    func updateUIView(_ uiView: ReaderView, context: Context) {
        uiView.onChange = { orientation = $0 }
    }

    /// Watches its window scene's geometry, which changes on every rotation, including a
    /// half turn from one landscape to the other.
    final class ReaderView: UIView {
        var onChange: ((UIInterfaceOrientation) -> Void)?
        private var observation: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observation = nil
            guard let scene = window?.windowScene else { return }

            report(scene.effectiveGeometry.interfaceOrientation)
            observation = scene.observe(\.effectiveGeometry, options: [.new]) { [weak self] scene, _ in
                MainActor.assumeIsolated {
                    self?.report(scene.effectiveGeometry.interfaceOrientation)
                }
            }
        }

        private func report(_ orientation: UIInterfaceOrientation) {
            // Never change SwiftUI state in the middle of a layout pass.
            Task { @MainActor [weak self] in
                self?.onChange?(orientation)
            }
        }
    }
}
