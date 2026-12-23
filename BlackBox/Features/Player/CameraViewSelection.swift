import SwiftUI

struct CameraViewSelection: View {
    let viewModel: VideoPlayerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s4) {
            ChoiceSegmentedControl(
                accessibilityLabel: "Camera view",
                options: [TripVideoRole.rear, .front, .combined],
                selection: Binding(
                    get: { viewModel.selectedCameraRole ?? .rear },
                    set: { viewModel.selectCameraRole($0) }
                )
            ) { $0.title }

            if viewModel.cameraNotice == nil, viewModel.selectedCameraRole != .combined, viewModel.hasCameraCoverageGaps {
                Text("Hatched marks show where this camera stopped. Playback skips them.")
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
            }
            if viewModel.selectedCameraRole == .combined {
                if !viewModel.isRetryingCombined, case .failed = viewModel.playerState {
                    Button("Try again") {
                        Task { await viewModel.retryCombinedCamera() }
                    }
                    .buttonStyle(.blackBox(.pill))
                }
                if let message = viewModel.combinedError {
                    Text(message)
                        .textStyle(.label)
                        .foregroundStyle(Palette.warning)
                }
            }
        }
    }
}
