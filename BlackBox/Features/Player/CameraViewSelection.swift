import SwiftUI

struct CameraViewSelection: View {
    let viewModel: VideoPlayerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s4) {
            Picker("Camera view", selection: Binding(
                get: { viewModel.selectedCameraRole ?? .rear },
                set: { viewModel.selectCameraRole($0) }
            )) {
                ForEach([TripVideoRole.rear, .front, .combined], id: \.self) { role in
                    Text(role.title).tag(role)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: Metrics.touch)

            if let notice = viewModel.cameraNotice {
                Text(notice).font(.caption)
            } else if viewModel.selectedCameraRole != .combined, viewModel.hasCameraCoverageGaps {
                Text("This view skips intervals without footage.").font(.caption)
            }
            if viewModel.selectedCameraRole == .combined {
                if !viewModel.isRetryingCombined, case .failed = viewModel.playerState {
                    Button("Retry Combined") {
                        Task { await viewModel.retryCombinedCamera() }
                    }
                    .frame(minHeight: Metrics.touch)
                }
                if let message = viewModel.combinedError {
                    Text(message).font(.caption)
                }
            }
        }
    }
}
