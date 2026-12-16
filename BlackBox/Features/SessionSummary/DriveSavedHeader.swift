import SwiftUI

/// The Summary's outcome header: an `accent` check disc, "Drive saved" and the time range.
struct DriveSavedHeader: View {
    let timeRange: String

    var body: some View {
        HStack(spacing: Spacing.s14) {
            Image(systemName: Icon.check.systemName)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Palette.accent)
                .frame(width: 52, height: 52)
                .background(Palette.accentSoft, in: .circle)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Drive saved")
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
