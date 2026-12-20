import SwiftUI

/// Shown once, before the first video recording, when location on video is on: the place and
/// coordinates will be part of the picture. Offers a trip without video instead.
/// Present it as a sheet; it sizes itself to its content.
struct LocationOnVideoNotice: View {
    let onStartRecording: () -> Void
    let onRecordTripOnly: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s16) {
            VideoOverlayPreview()

            VStack(alignment: .leading, spacing: Spacing.s8) {
                Text("Your location will be on the video")
                    .font(.custom(FontName.sansBold, size: 21, relativeTo: .title2))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                Text("New videos show the place name and coordinates in the picture, next to the time and speed. They stay in the video when you trim, merge or share it, so anyone you send it to can see them.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: Spacing.s10) {
                Button("Start recording", action: onStartRecording)
                    .buttonStyle(.blackBox(.primary))
                Button("Record trip only instead", action: onRecordTripOnly)
                    .buttonStyle(.blackBox(.secondary))
            }

            Text("You’ll see this once. You can turn it off any time in Settings.")
                .textStyle(.label, weight: .medium)
                .foregroundStyle(Palette.inkMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, -Spacing.s4)
        }
        .padding(.top, Spacing.s24)
        .padding(.horizontal, Spacing.s20)
        .padding(.bottom, Spacing.s8)
    }
}

#Preview {
    LocationOnVideoNotice(onStartRecording: {}, onRecordTripOnly: {})
        .background(Palette.surfaceRaised)
}
