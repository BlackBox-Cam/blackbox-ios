import SwiftUI
import UIKit

/// The video at the top of Drive detail: a 16:9 picture with a play button and the length. A
/// both-cameras drive adds Rear only / Front only / Combined under it, and the picture follows
/// the choice: the road, the cabin, or the road with the cabin inset.
struct DriveVideoHero: View {
    let thumbnail: UIImage?
    let duration: String
    let usesDualCamera: Bool
    @Binding var role: TripVideoRole
    let onPlay: () -> Void

    var body: some View {
        VStack(spacing: Spacing.s8) {
            Button(action: onPlay) {
                picture
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        Image(systemName: Icon.play.systemName)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .background(Color.black.opacity(0.6), in: .circle)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Text(duration)
                            .font(.custom(FontName.numericSemiBold, size: 12, relativeTo: .caption).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.vertical, 3)
                            .padding(.horizontal, Spacing.s8)
                            .background(Color.black.opacity(0.72), in: .rect(cornerRadius: 6))
                            .padding(Spacing.s10)
                    }
                    .clipShape(.rect(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(usesDualCamera ? "Play \(role.title)" : "Play video")

            if usesDualCamera {
                ChoiceSegmentedControl(
                    accessibilityLabel: "Camera view",
                    options: [TripVideoRole.rear, .front, .combined],
                    selection: $role
                ) { $0.title }
            }
        }
    }

    @ViewBuilder
    private var picture: some View {
        if usesDualCamera, role == .front {
            CabinPlaceholder(iconSize: 30)
        } else {
            VideoThumbnail(image: thumbnail, cornerRadius: 0)
                .overlay(alignment: .topLeading) {
                    if usesDualCamera, role == .combined {
                        CabinPlaceholder(iconSize: 16)
                            .frame(width: 112, height: 63)
                            .clipShape(.rect(cornerRadius: 8))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8).strokeBorder(.white, lineWidth: 2)
                            }
                            .padding(Spacing.s10)
                    }
                }
        }
    }
}

/// The front camera's picture where no frame of it has been made: the cabin colour with a
/// person glyph.
private struct CabinPlaceholder: View {
    let iconSize: CGFloat

    var body: some View {
        Palette.camera
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: iconSize))
                    .foregroundStyle(Palette.onFootage.opacity(0.6))
            }
            .accessibilityHidden(true)
    }
}
