import SwiftUI

/// The design system's AlertDialog: stops the driver for a decision that cannot wait
/// (overheating, storage full). Lead with reassurance; the first action is the recommended one,
/// the second is always the safe way out. Present it over a `Palette.scrim` layer.
struct AlertDialogCard<Actions: View>: View {
    enum Tone {
        /// Overheating: `record` on `recordSoft`.
        case critical
        /// Storage: `warning` on `warningSoft`.
        case warning
    }

    let icon: Icon
    let title: String
    let message: String
    var tone: Tone = .critical
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: Spacing.s10) {
            Image(systemName: icon.systemName)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(tone == .critical ? Palette.record : Palette.warning)
                .frame(width: 60, height: 60)
                .background(tone == .critical ? Palette.recordSoft : Palette.warningSoft, in: .circle)
                .accessibilityHidden(true)

            Text(title)
                .textStyle(.headline)
                .foregroundStyle(Palette.ink)
                .padding(.top, Spacing.s4)
                .accessibilityAddTraits(.isHeader)

            Text(message)
                .textStyle(.body)
                .foregroundStyle(Palette.inkMuted)
                .lineSpacing(3)

            VStack(spacing: Spacing.s10) {
                actions
            }
            .padding(.top, Spacing.s8)
        }
        .multilineTextAlignment(.center)
        .padding(.top, Spacing.s24)
        .padding([.horizontal, .bottom], Spacing.s20)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xxl))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

#Preview {
    ZStack {
        Palette.scrim.ignoresSafeArea()
        AlertDialogCard(
            icon: .thermometer,
            title: "Phone is overheating",
            message: "Recording continues at lower quality. Pull over and end the drive soon to protect your phone and footage."
        ) {
            Button("End and save drive") {}
                .buttonStyle(.blackBox(.destructiveFill))
            Button("Keep recording") {}
                .buttonStyle(.blackBox(.secondary))
        }
        .padding(.horizontal, Spacing.s16)
    }
}
