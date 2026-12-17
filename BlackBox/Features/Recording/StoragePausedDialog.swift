import SwiftUI

/// Shown when recording paused because storage ran out. "Free up space" applies the
/// "When full, delete" rule now and resumes; ending the drive saves it.
struct StoragePausedDialog: View {
    let remainingBytes: Int64?
    let isFreeingSpace: Bool
    let couldNotFreeSpace: Bool
    let onFreeUpSpace: () -> Void
    let onEndDrive: () -> Void

    var body: some View {
        ZStack {
            Palette.scrim
                .ignoresSafeArea()
                .accessibilityHidden(true)

            AlertDialogCard(
                icon: .storage,
                title: "Recording paused",
                message: message,
                tone: .warning,
                layout: .wide
            ) {
                Button(action: onFreeUpSpace) {
                    if isFreeingSpace {
                        ProgressView()
                            .tint(Palette.onAccent)
                            .accessibilityLabel("Freeing up space")
                    } else {
                        Text("Free up space")
                    }
                }
                .buttonStyle(.blackBox(.primary, compact: true))
                .disabled(isFreeingSpace || couldNotFreeSpace)

                Button("End and save drive", action: onEndDrive)
                    .buttonStyle(.blackBox(.secondary, compact: true))
                    .disabled(isFreeingSpace)
            }
            .padding(.horizontal, Spacing.s16)
        }
    }

    private var message: String {
        if couldNotFreeSpace {
            return "Nothing more can be deleted under your “When full, delete” setting. "
                + "End the drive to save it, then free up space in History or Clips."
        }

        let left = remainingBytes.map { " (\(DisplayFormatting.fileSize($0)) left)" } ?? ""
        return "Storage is full\(left), so recording is paused. "
            + "Free up space to keep recording, or end the drive to save it."
    }
}
