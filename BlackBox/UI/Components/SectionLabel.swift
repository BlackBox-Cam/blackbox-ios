import SwiftUI

/// Day labels above list rows and section labels above settings groups:
/// `caption` at weight 600 in `inkMuted`.
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .textStyle(.caption, weight: .semibold)
            .foregroundStyle(Palette.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.s4)
            .padding(.top, Spacing.s6)
            .accessibilityAddTraits(.isHeader)
    }
}
