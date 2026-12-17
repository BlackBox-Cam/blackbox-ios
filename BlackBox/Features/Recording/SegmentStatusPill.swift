import SwiftUI

/// Bottom right of the footage: which segment is recording, when it last saved, and the
/// distance so far ("Segment 5 · last saved 1 min ago · 7.9 km").
struct SegmentStatusPill: View {
    /// "Segment 5 · last saved 1 min ago" for a given moment.
    let segmentStatus: (Date) -> String
    /// Distance so far, "7.9 km".
    let distance: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let status = segmentStatus(context.date)

            HStack(spacing: 0) {
                Text("\(status) · ")
                Text(distance)
                    .font(Typography.timestamp.font)
            }
            .textStyle(.label, weight: .medium)
            .foregroundStyle(Palette.onHud)
            .lineLimit(1)
            .padding(.horizontal, Spacing.s8)
            .padding(.vertical, Spacing.s4)
            .background(Palette.hud, in: .rect(cornerRadius: Radius.xs))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(status). \(distance) driven")
        }
    }
}
