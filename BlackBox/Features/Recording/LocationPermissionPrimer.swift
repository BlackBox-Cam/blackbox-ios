import SwiftUI

/// Explains location access before iOS asks for it: what "While using the app" is needed for,
/// and what "Always" adds for planned trips. Shown when a trip starts and location hasn't
/// been asked for yet.
struct LocationPermissionPrimer: View {
    let onContinue: () -> Void
    let onNotNow: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s16) {
                HStack {
                    Spacer()
                    Button("Close", systemImage: Icon.close.systemName, action: onNotNow)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 40, height: 40)
                        .background(Palette.surfaceControl, in: .circle)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                        .contentShape(.rect)
                        .buttonStyle(.plain)
                }

                Image(systemName: Icon.gps.systemName)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 72, height: 72)
                    .background(Palette.accentSoft, in: .circle)
                    .padding(.top, Spacing.s12)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Spacing.s8) {
                    Text("Allow location access")
                        .textStyle(.titleLarge)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("BlackBox uses your location to measure speed and distance, draw your route and put the place on your video.")
                        .textStyle(.bodyStrong, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SetupOptionRow(title: "While using the app", tag: "NEEDED", detail: "For any recording, with or without video.")
                SetupOptionRow(title: "Always", tag: "FOR PLANS", tagTone: .accent, detail: "Lets a planned trip start and stop on its own while BlackBox is in the background.")

                Text("Trip only never uses the camera or microphone. You can change this any time in Settings.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.s10) {
                Button("Continue", action: onContinue)
                    .buttonStyle(.blackBox(.primary))
                Button("Not now", action: onNotNow)
                    .buttonStyle(.blackBox(.ghost))
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.bottom, Spacing.s8)
            .background(Palette.surface)
        }
        .screenBackground()
    }
}

#Preview {
    LocationPermissionPrimer(onContinue: {}, onNotNow: {})
}
