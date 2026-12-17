import SwiftUI

/// The 28pt circle at the end of a Merge row: the part number on `accent` once chosen,
/// an empty `line` ring before.
struct MergeOrderBadge: View {
    let order: Int?

    var body: some View {
        ZStack {
            if let order {
                Circle()
                    .fill(Palette.accent)

                Text(order.formatted(.number))
                    .textStyle(.numericLabel, weight: .bold)
                    .foregroundStyle(Palette.onAccent)
            } else {
                Circle()
                    .strokeBorder(Palette.line, lineWidth: 2)
            }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}
