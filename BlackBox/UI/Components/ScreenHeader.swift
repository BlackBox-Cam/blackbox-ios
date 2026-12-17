import SwiftUI

/// Large title for tab screens (`title-xl`) with an optional subtitle and trailing action.
/// Tab screens use this in place of a navigation-bar large title so the type matches the design.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    /// Small text shown above the title (Home's date line).
    var eyebrow: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: eyebrow == nil ? .top : .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if let eyebrow {
                    Text(eyebrow)
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }

                Text(title)
                    .textStyle(.titleXL)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)

                if let subtitle {
                    Text(subtitle)
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .padding(.top, 1)
                }
            }

            Spacer(minLength: Spacing.s12)

            trailing
        }
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, eyebrow: String? = nil) {
        self.init(title: title, subtitle: subtitle, eyebrow: eyebrow) { EmptyView() }
    }
}
