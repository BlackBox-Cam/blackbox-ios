import SwiftUI

/// One measured value with its label, for grids of two or three.
/// Label above, value below; the unit is smaller and muted so the number reads first.
struct StatTile: View {
    enum Size {
        /// `stat-lg` value (24pt), summary tiles.
        case large
        /// `stat` value (20pt), trim Start / End / Length.
        case regular
    }

    let label: String
    let value: String
    var unit: String?
    var size: Size = .large
    /// Marks the one derived value the user is shaping (trim Length). At most once per group.
    var isAccented = false

    var body: some View {
        VStack(alignment: .leading, spacing: size == .large ? Spacing.s4 : 2) {
            Text(label)
                .textStyle(.label)
                .foregroundStyle(isAccented ? Palette.accent : Palette.inkMuted)

            HStack(alignment: .firstTextBaseline, spacing: Spacing.s4) {
                Text(value)
                    .textStyle(size == .large ? .statLarge : .stat)

                if let unit {
                    Text(unit)
                        .textStyle(.body)
                        .foregroundStyle(isAccented ? Palette.accent : Palette.inkMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isAccented ? Palette.accent : Palette.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, size == .large ? Spacing.s16 : Spacing.s14)
        .padding(.vertical, size == .large ? Spacing.s14 : Spacing.s12)
        .background(
            isAccented ? Palette.accentSoft : Palette.surfaceRaised,
            in: .rect(cornerRadius: size == .large ? Radius.lg : 16)
        )
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    Grid(horizontalSpacing: Spacing.s10, verticalSpacing: Spacing.s10) {
        GridRow {
            StatTile(label: "Duration", value: "42:18")
            StatTile(label: "Distance", value: "28.4", unit: "km")
        }
        GridRow {
            StatTile(label: "Start", value: "12:04", size: .regular)
            StatTile(label: "Length", value: "1:24", size: .regular, isAccented: true)
        }
    }
    .padding()
    .background(Palette.surface)
}
