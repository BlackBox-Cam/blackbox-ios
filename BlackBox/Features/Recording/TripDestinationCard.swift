import SwiftUI

/// The trip screen's "To East Legon" card: where a planned trip is heading and how far is left.
/// The distance left is the planned route less what has been driven; it is hidden without a route preview.
struct TripDestinationCard: View {
    let destination: String
    let stopsAutomatically: Bool
    let remainingMetres: Double?

    var body: some View {
        HStack(spacing: Spacing.s12) {
            Image(systemName: Icon.destination.systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 36, height: 36)
                .background(Palette.accentSoft, in: .rect(cornerRadius: Radius.sm))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("To \(destination)")
                    .textStyle(.label)
                    .foregroundStyle(Palette.onHud)
                    .lineLimit(1)
                Text(stopsAutomatically ? "Stops automatically on arrival" : "You stop this trip yourself")
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.onHudMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let remainingMetres {
                let parts = DisplayFormatting.distanceParts(remainingMetres)
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s4) {
                    Text("\(parts.value) \(parts.unit)")
                        .font(.custom(FontName.numericSemiBold, size: 22, relativeTo: .title2).monospacedDigit())
                        .foregroundStyle(Palette.onHud)
                    Text("left")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.onHudMuted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(parts.value) \(parts.unit) left")
            }
        }
        .padding(.vertical, Spacing.s12)
        .padding(.horizontal, Spacing.s14)
        .background(Palette.hud, in: .rect(cornerRadius: Radius.lg))
        .accessibilityElement(children: .combine)
    }
}
