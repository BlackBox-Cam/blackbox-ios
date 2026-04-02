import SwiftUI

struct ActiveSessionView: View {
    @State private var viewModel: ActiveSessionViewModel
    let onStopSession: (_ sessionId: String) -> Void

    init(viewModel: ActiveSessionViewModel, onStopSession: @escaping (_ sessionId: String) -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.onStopSession = onStopSession
    }

    var body: some View {
        ZStack {
            CameraPreviewRepresentable(session: viewModel.cameraService.engine.captureSession)
                .ignoresSafeArea()
                .onTapGesture(count: 2) {
                    viewModel.toggleCamera()
                }
                .accessibilityLabel("Camera preview")
                .accessibilityHint("Double-tap to switch cameras")

            VStack(spacing: 0) {
                RecordingTopHUD(
                    sessionState: viewModel.sessionState,
                    formattedTime: viewModel.formattedElapsedTime,
                    isMuted: viewModel.isMuted
                )

                Spacer()

                SpeedDisplay(currentSpeed: viewModel.currentSpeed)

                Spacer()

                RecordingBottomControls(
                    isMuted: viewModel.isMuted,
                    sessionState: viewModel.sessionState,
                    onToggleMute: { viewModel.toggleMute() },
                    onTogglePause: { viewModel.togglePause() },
                    onStop: {
                        Task {
                            if let sessionId = await viewModel.stopSession() {
                                onStopSession(sessionId)
                            }
                        }
                    }
                )
            }
        }
        .navigationTitle("Recording")
        .task {
            await viewModel.onAppear()
        }
    }
}

#Preview {
    NavigationStack {
        ActiveSessionView(
            viewModel: ActiveSessionViewModel(cameraService: CameraService(), activeVideoCodec: .hevc),
            onStopSession: { _ in }
        )
    }
}
