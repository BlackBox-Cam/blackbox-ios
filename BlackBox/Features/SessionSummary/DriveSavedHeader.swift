import SwiftUI

/// The Summary's outcome header: an `accent` check disc, "Drive saved" or "Trip saved", and the time range.
struct DriveSavedHeader: View {
    var title = "Drive saved"
    let timeRange: String

    var body: some View {
        HStack(spacing: Spacing.s14) {
            Image(systemName: Icon.check.systemName)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Palette.accent)
                .frame(width: 48, height: 48)
                .background(Palette.accentSoft, in: .circle)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.titleLarge)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)

                Text(timeRange)
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkMuted)
            }

            Spacer(minLength: 0)
        }
    }
}
