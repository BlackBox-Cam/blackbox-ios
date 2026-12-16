import SwiftUI

/// The HUD speed panel: `speed-hero` number (never smaller than 76pt) with its unit,
/// readable in one glance at arm's length, plus a detail line.
struct SpeedDisplay: View {
    let currentSpeed: String
    let unitLabel: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s6) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s6) {
                Text(currentSpeed)
                    .textStyle(.speedHero)
                    .foregroundStyle(Palette.onHud)
                    .contentTransition(.numericText())

                Text(unitLabel)
                    .textStyle(.button, weight: .semibold)
                    .foregroundStyle(Palette.onHudMuted)
            }

            Text(detail)
                .textStyle(.label, weight: .medium)
                .foregroundStyle(Palette.onHudMuted)
        }
        .padding(.top, Spacing.s14)
        .padding(.horizontal, 18)
        .padding(.bottom, Spacing.s12)
        .background(Palette.hud, in: .rect(cornerRadius: Spacing.s24))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speed \(currentSpeed) \(unitLabel). \(detail)")
    }
}

#Preview {
    SpeedDisplay(currentSpeed: "62", unitLabel: "km/h", detail: "Rear camera")
        .padding()
        .background(Palette.cameraSky)
}
