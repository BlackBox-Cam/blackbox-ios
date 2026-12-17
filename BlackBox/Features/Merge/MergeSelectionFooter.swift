import SwiftUI

/// The bar under the Merge list: how many are chosen, their length and size, and Review.
/// Review stays in place while off, and the line above it says why.
struct MergeSelectionFooter: View {
    let countLabel: String
    let totalLabel: String
    let canReview: Bool
    let isPreparing: Bool
    let onReview: () -> Void

    var body: some View {
        HStack(spacing: Spacing.s14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(countLabel)
                    .textStyle(.bodyStrong, weight: .bold)
                    .foregroundStyle(Palette.ink)

                Text(totalLabel)
                    .textStyle(.numericLabel)
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button(action: onReview) {
                if isPreparing {
                    ProgressView()
                        .tint(Palette.onAccent)
                        .accessibilityLabel("Opening review")
                } else {
                    Text("Review")
                }
            }
            .buttonStyle(.blackBox(.primary, fullWidth: false))
            .disabled(!canReview)
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.top, Spacing.s14)
        .padding(.bottom, Spacing.s8)
        .background {
            Palette.surfaceRaised
                .ignoresSafeArea()
                .overlay(alignment: .top) {
                    Palette.line.frame(height: 1)
                }
        }
    }
}
