import SwiftUI

/// Home's "Last drive" card: a route thumbnail, when it was, and one line of figures
/// ("28.4 km · 42:18 · avg 41 km/h"). The whole card opens the drive.
struct LastDriveCard: View {
    let session: Session
    let route: RecordedRoute?
    let settings: AppSettings
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: Spacing.s12) {
                RouteThumbnail(route: route, showsBasemap: session.recordingMode == .noMedia, cornerRadius: 12)
                    .frame(width: 84, height: 64)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Spacing.s8) {
                        Text("Last drive")
                            .textStyle(.bodyStrong)
                            .foregroundStyle(Palette.ink)
                        if session.usesDualCamera == true {
                            InfoChip(text: "3 views", icon: .views)
                        }
                    }

                    Text(DisplayFormatting.driveTimeRange(start: session.startTime, end: session.endTime))
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)

                    Text("\(distance) · \(duration) · \(Text("avg \(settings.formatSpeed(session.averageSpeedKmh))").font(.custom(FontName.numericMedium, size: 14, relativeTo: .subheadline)).foregroundStyle(Palette.inkMuted))")
                        .font(.custom(FontName.numericSemiBold, size: 14, relativeTo: .subheadline).monospacedDigit())
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: Icon.chevronRight.systemName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Spacing.s12)
            .padding(.leading, Spacing.s12)
            .padding(.trailing, Spacing.s14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
            .contentShape(.rect(cornerRadius: Radius.xl))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last drive\(session.usesDualCamera == true ? ", 3 views" : ""), \(DisplayFormatting.driveTimeRange(start: session.startTime, end: session.endTime)). \(distance), \(duration), average \(settings.formatSpeed(session.averageSpeedKmh)).")
        .accessibilityHint("Opens the drive's details")
        .accessibilityAddTraits(.isButton)
    }

    private var distance: String {
        session.distanceCoverage == .unavailable ? "No distance" : DisplayFormatting.distance(session.totalDistanceMetres)
    }

    private var duration: String {
        DisplayFormatting.sessionDuration(seconds: session.duration(), style: .adaptiveHistoryList)
    }
}
