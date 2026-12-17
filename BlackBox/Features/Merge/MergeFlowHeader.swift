import SwiftUI

/// Back arrow, a `title` heading and a one-line hint, as the merge screens open.
struct MergeFlowHeader: View {
    let title: String
    let subtitle: String
    let backLabel: String
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: Spacing.s4) {
            Button(backLabel, systemImage: Icon.back.systemName, action: onBack)
                .labelStyle(.iconOnly)
                .buttonStyle(.icon(.plain(emphasised: true)))
                .accessibilityLabel(backLabel)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.title)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)

                Text(subtitle)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, -Spacing.s12)
    }
}
