import SwiftUI

/// The date and time over the footage, in the `timestamp` style ("16 DEC 2026 · 08:36:51").
struct LiveTimestamp: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(Self.text(for: context.date))
                .textStyle(.timestamp)
                .foregroundStyle(Palette.onHud)
                .padding(.horizontal, Spacing.s8)
                .padding(.vertical, Spacing.s4)
                .background(Palette.hud, in: .rect(cornerRadius: Radius.xs))
        }
        .accessibilityHidden(true)
    }

    private static func text(for date: Date) -> String {
        let day = date.formatted(.dateTime.day().month(.abbreviated).year()).uppercased()
        let time = date.formatted(.dateTime.hour().minute().second())
        return "\(day) · \(time)"
    }
}
