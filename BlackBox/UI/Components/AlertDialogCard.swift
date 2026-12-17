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

    enum Layout {
        /// Portrait: 60pt icon, actions stacked.
        case stacked
        /// Landscape (the recording screen): 440pt wide, 48pt icon, actions side by side.
        /// Give the actions `.blackBox(_, compact: true)` so they share one height.
        case wide
    }

    let icon: Icon
    let title: String
    let message: String
    var tone: Tone = .critical
    var layout: Layout = .stacked
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: layout == .wide ? Spacing.s8 : Spacing.s10) {
            Image(systemName: icon.systemName)
                .font(.system(size: layout == .wide ? 24 : 26, weight: .semibold))
                .foregroundStyle(tone == .critical ? Palette.record : Palette.warning)
                .frame(width: iconSize, height: iconSize)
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

            actionStack
                .padding(.top, Spacing.s8)
        }
        .multilineTextAlignment(.center)
        .padding(.top, layout == .wide ? Spacing.s20 : Spacing.s24)
        .padding(.bottom, Spacing.s20)
        .padding(.horizontal, layout == .wide ? Spacing.s24 : Spacing.s20)
        .frame(maxWidth: layout == .wide ? 440 : nil)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xxl))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var iconSize: CGFloat {
        layout == .wide ? 48 : 60
    }

    @ViewBuilder
    private var actionStack: some View {
        switch layout {
        case .stacked:
            VStack(spacing: Spacing.s10) { actions }
        case .wide:
            HStack(spacing: Spacing.s10) { actions }
        }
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
