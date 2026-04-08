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
            CameraPreviewRepresentable(session: viewModel.captureSession)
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
                    currentSpeed: viewModel.currentSpeed,
                    isMuted: viewModel.isMuted
                )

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
        .task {
            await viewModel.onAppear()
        }
        .onChange(of: viewModel.completedSessionID) { _, sessionId in
            guard let sessionId else { return }
            onStopSession(sessionId)
        }
    }
}

#Preview {
    let database = try! DatabaseManager()

    NavigationStack {
        ActiveSessionView(
            viewModel: ActiveSessionViewModel(
                cameraService: CameraService(),
                locationService: LocationService(),
                speedService: SpeedService(),
                audioSessionService: AudioSessionService(),
                storageService: StorageService(database: database),
                database: database,
                activeVideoCodec: .hevc
            ),
            onStopSession: { _ in }
        )
    }
}
