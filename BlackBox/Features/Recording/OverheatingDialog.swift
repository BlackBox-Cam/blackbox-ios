import SwiftUI

/// Blocks the driver only when the phone is overheating. The recommended action ends the
/// drive (and saves it); the second is the safe way out.
struct OverheatingDialog: View {
    let onEndDrive: () -> Void
    let onKeepRecording: () -> Void

    var body: some View {
        ZStack {
            Palette.scrim
                .ignoresSafeArea()
                .accessibilityHidden(true)

            AlertDialogCard(
                icon: .thermometer,
                title: "Phone is overheating",
                message: "Recording continues at lower quality. Pull over and end the drive soon to protect your phone and footage.",
                layout: .wide
            ) {
                Button("End and save drive", action: onEndDrive)
                    .buttonStyle(.blackBox(.destructiveFill, compact: true))

                Button("Keep recording", action: onKeepRecording)
                    .buttonStyle(.blackBox(.secondary, compact: true))
            }
            .padding(.horizontal, Spacing.s16)
        }
    }
}
