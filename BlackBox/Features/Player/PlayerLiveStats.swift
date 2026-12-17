import SwiftUI

/// Speed now, distance so far and top speed so far, at the frame on screen.
struct PlayerLiveStats: View {
    let reading: DriveTelemetry.Reading
    let unitLabel: String
    let formatSpeed: (Double) -> String

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: Spacing.s8) {
            GridRow {
                LiveStat(value: formatSpeed(reading.speedKmh), label: "\(unitLabel) now")
                LiveStat(value: DisplayFormatting.distance(reading.distanceMetres), label: "so far")
                LiveStat(value: formatSpeed(reading.topSpeedKmh), label: "top \(unitLabel)")
            }
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.vertical, Spacing.s14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
    }
}

private struct LiveStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .textStyle(.statSmall)
                .foregroundStyle(Palette.ink)
                .contentTransition(.numericText())

            Text(label)
                .textStyle(.tabLabel)
                .foregroundStyle(Palette.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
