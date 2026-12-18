import SwiftUI

/// Home's "Last drive" card: one link to the drive, with its four key figures.
struct LastDriveCard: View {
    let session: Session
    let settings: AppSettings
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: Spacing.s12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last drive")
                            .textStyle(.bodyStrong)
                            .foregroundStyle(Palette.ink)

                        Text(DisplayFormatting.driveTimeRange(start: session.startTime, end: session.endTime))
                            .textStyle(.label, weight: .medium)
                            .foregroundStyle(Palette.inkMuted)
                    }

                    Spacer()

                    Image(systemName: Icon.chevronRight.systemName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.inkMuted)
                        .accessibilityHidden(true)
                }

                Grid(alignment: .leading, horizontalSpacing: Spacing.s8) {
                    GridRow {
                        DriveFigure(
                            value: DisplayFormatting.sessionDuration(
                                seconds: session.duration(),
                                style: .adaptiveHistoryList
                            ),
                            label: "Duration"
                        )
                        DriveFigure(value: distance.value, unit: distance.unit, label: distanceLabel)
                        DriveFigure(value: settings.formatSpeedValue(session.averageSpeedKmh), label: "Avg \(settings.speedUnitLabel)")
                        DriveFigure(value: settings.formatSpeedValue(session.topSpeedKmh), label: "Top \(settings.speedUnitLabel)")
                    }
                }
            }
            .padding(.vertical, Spacing.s16)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
            .contentShape(.rect(cornerRadius: Radius.xl))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Last drive, \(DisplayFormatting.driveTimeRange(start: session.startTime, end: session.endTime))")
        .accessibilityHint("Opens the drive's details")
    }

    private var distance: (value: String, unit: String?) {
        if session.distanceCoverage == .unavailable {
            return ("Unavailable", nil)
        }
        return DisplayFormatting.distanceParts(session.totalDistanceMetres)
    }

    private var distanceLabel: String {
        session.distanceCoverage == .partial ? "Partial distance" : "Distance"
    }
}

/// One figure in a compact metric strip: `numeric` value (19pt) over an 11pt muted label.
struct DriveFigure: View {
    let value: String
    var unit: String?
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.custom(FontName.numericSemiBold, size: 19, relativeTo: .headline).monospacedDigit())
                    .foregroundStyle(Palette.ink)

                if let unit {
                    Text(unit)
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            Text(label)
                .textStyle(.tabLabel, weight: .medium)
                .foregroundStyle(Palette.inkMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
