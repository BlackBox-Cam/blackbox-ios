import SwiftUI

/// One part in the Merging list: a filled `accent` check once joined, an `accent` ring before.
struct MergeProgressStepRow: View {
    let label: String
    let isDone: Bool

    var body: some View {
        HStack(spacing: Spacing.s10) {
            ZStack {
                if isDone {
                    Circle()
                        .fill(Palette.accent)

                    Image(systemName: Icon.check.systemName)
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(Palette.onAccent)
                } else {
                    Circle()
                        .strokeBorder(Palette.accent, lineWidth: 2)
                }
            }
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)

            Text(label)
                .textStyle(.body)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isDone ? "Joined" : "Waiting")
    }
}
