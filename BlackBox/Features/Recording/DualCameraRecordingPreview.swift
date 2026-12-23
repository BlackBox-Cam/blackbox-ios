import SwiftUI

/// Both cameras while recording: one feed fills the footage and the other sits in a 160 × 90
/// inset under the top pills, with a 2pt white ring and a "Front"/"Rear" tag. Tapping the inset
/// swaps the two previews only; both cameras keep recording either way. A feed that has stopped
/// shows a dark "Front stopped" tile in its place.
struct DualCameraRecordingPreview: View {
    let viewModel: ActiveSessionViewModel
    let leadingInset: CGFloat
    @Binding var fullRole: TripVideoRole

    static let insetSize = CGSize(width: 160, height: 90)
    /// The inset's top edge, just under the REC and GPS pills.
    static let insetTop: CGFloat = 72

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    ForEach([TripVideoRole.rear, .front], id: \.self) { role in
                        let isFull = role == fullRole
                        let isStopped = viewModel.sessionState == .recording
                            && !viewModel.isFeedRecording(role, at: context.date)
                        feed(role, isFull: isFull, isStopped: isStopped)
                            .frame(
                                width: isFull ? geometry.size.width : Self.insetSize.width,
                                height: isFull ? geometry.size.height : Self.insetSize.height
                            )
                            .clipShape(.rect(cornerRadius: isFull ? 0 : Radius.md))
                            .overlay {
                                if !isFull {
                                    RoundedRectangle(cornerRadius: Radius.md)
                                        .strokeBorder(.white.opacity(0.85), lineWidth: 2)
                                        .allowsHitTesting(false)
                                }
                            }
                            .offset(
                                x: isFull ? 0 : leadingInset,
                                y: isFull ? 0 : Self.insetTop
                            )
                            .zIndex(isFull ? 0 : 1)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func feed(_ role: TripVideoRole, isFull: Bool, isStopped: Bool) -> some View {
        let name = role == .front ? "Front" : "Rear"
        ZStack(alignment: .bottomLeading) {
            CameraPreviewRepresentable(
                session: viewModel.captureSession, captureEngine: viewModel.captureEngine,
                isSwitchingCamera: false, role: role
            )
            .accessibilityHidden(true)

            if isStopped {
                VStack(spacing: Spacing.s4) {
                    Image(systemName: Icon.cameraOff.systemName)
                        .font(.system(size: isFull ? 28 : 18, weight: .semibold))
                        .foregroundStyle(Palette.warning)
                    Text("\(name) stopped")
                        .textStyle(isFull ? .bodyStrong : .label, weight: .semibold)
                        .foregroundStyle(Palette.onFootage)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.camera)
            }

            if !isFull {
                Text(name)
                    .font(.custom(FontName.sansSemiBold, size: 11, relativeTo: .caption2))
                    .foregroundStyle(.white)
                    .padding(.vertical, 2)
                    .padding(.horizontal, 7)
                    .background(.black.opacity(0.72), in: .rect(cornerRadius: 6))
                    .padding(6)
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            guard !isFull else { return }
            withAnimation(.easeOut(duration: 0.2)) { fullRole = role }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isFull ? "\(name) camera view" : (isStopped ? "\(name) camera stopped" : "\(name) camera view"))
        .accessibilityHint(isFull ? "" : "Swaps with the larger view")
        .accessibilityAddTraits(isFull ? [] : .isButton)
    }
}
