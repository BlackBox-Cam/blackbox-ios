import SwiftUI

struct DualCameraRecordingPreview: View {
    let viewModel: ActiveSessionViewModel
    let leadingInset: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            GeometryReader { geometry in
                let insetWidth = min(geometry.size.width * 0.28, 220)
                ZStack(alignment: .topTrailing) {
                    feed(.rear, label: "Rear camera", at: context.date)
                    feed(.front, label: "Front camera", at: context.date)
                        .aspectRatio(16.0 / 9, contentMode: .fit)
                        .frame(width: insetWidth)
                        .clipShape(.rect(cornerRadius: Radius.md))
                        .padding(.top, Spacing.s20 * 3)
                        .padding(.trailing, leadingInset)
                }
            }
        }
    }

    private func feed(_ role: TripVideoRole, label: String, at date: Date) -> some View {
        ZStack(alignment: .bottomLeading) {
            CameraPreviewRepresentable(
                session: viewModel.captureSession, captureEngine: viewModel.captureEngine,
                isSwitchingCamera: false, role: role
            )
            .accessibilityHidden(true)
            if viewModel.sessionState == .recording, !viewModel.isFeedRecording(role, at: date) {
                Text("\(label) · No footage")
                    .font(.caption)
                    .padding(Spacing.s4)
                    .background(.black.opacity(0.8), in: .rect(cornerRadius: Radius.md))
                    .foregroundStyle(.white)
                    .padding(Spacing.s4)
            }
        }
        .accessibilityLabel(label)
    }
}
