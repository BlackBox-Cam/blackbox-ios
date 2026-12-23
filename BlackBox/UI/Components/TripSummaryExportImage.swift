import SwiftUI

/// The trip summary picture for a Trip Only or video drive, 540 × 675 points rendered at 2×
/// (1080 × 1350): the date and times, the distance, the recorded route on a map, duration,
/// speeds and stops, and how complete the GPS was. Without a map (offline) the route is drawn
/// on a plain background. No coordinates, and no place names beyond the plan's start and end.
struct TripSummaryExportImage: View {
    struct Stops {
        let visited: Int
        let total: Int
    }

    let session: Session
    let route: RecordedRoute?
    let metrics: TripExportRequest.Metrics
    /// The plan's start and end names, if the trip was planned.
    let places: (start: String, end: String)?
    let stops: Stops?
    /// From `TripSummaryMap`; `nil` draws the route without a map.
    var mapImage: UIImage?

    private let muted = Color(red: 0xA2 / 255, green: 0xA7 / 255, blue: 0xAD / 255)
    private let ink = Color(red: 0xEC / 255, green: 0xEA / 255, blue: 0xE6 / 255)
    private let tile = Color(red: 0x1B / 255, green: 0x1E / 255, blue: 0x22 / 255)
    private let background = Color(red: 0x12 / 255, green: 0x14 / 255, blue: 0x16 / 255)
    private let green = Color(red: 0x6C / 255, green: 0xC6 / 255, blue: 0xAE / 255)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            Spacer(minLength: 12)
            footer
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 38)
        .padding(.vertical, 32)
        .frame(width: 540, height: 675, alignment: .topLeading)
        .background(background)
        .environment(\.colorScheme, .dark)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("BlackBox")
                    .font(.custom(FontName.sansBold, size: 22))
                Spacer()
                Text(session.recordingMode == .video ? "Video" : "Trip only")
                    .font(.custom(FontName.sansSemiBold, size: 18))
                    .foregroundStyle(green)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(green.opacity(0.16), in: .capsule)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(session.startTime.formatted(date: .complete, time: .omitted))
                    .font(.custom(FontName.sansSemiBold, size: 25))
                Text(timeLine)
                    .font(.custom(FontName.numericMedium, size: 21))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }

            distance

            if let mapImage {
                Image(uiImage: mapImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: TripSummaryMap.size.width, height: TripSummaryMap.size.height)
                    .clipShape(.rect(cornerRadius: 18))
            } else if let route, route.coverage != .checkpoints, route.sections.contains(where: { $0.coordinates.count > 1 }) {
                RecordedRouteDiagram(route: route, plannedRoute: nil, selected: nil) { _ in }
                    .frame(height: TripSummaryMap.size.height)
                    .frame(maxWidth: .infinity)
            }

            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    tileView("Duration", value: metrics.duration, unit: nil)
                    tileView("Average", value: metrics.averageSpeed, unit: nil)
                }
                GridRow {
                    tileView("Top speed", value: metrics.topSpeed, unit: nil)
                    if let stops {
                        tileView("Stops", value: "\(stops.visited)", unit: "of \(stops.total) visited")
                    } else {
                        tileView("Stops", value: "None", unit: nil)
                    }
                }
            }

        }
    }

    private var footer: some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(coverage.isFull ? green : Palette.warning)
                    .frame(width: 11, height: 11)
                Text(coverage.label)
            }
            Spacer()
            if mapImage != nil {
                // Apple Maps snapshots need their attribution shown.
                Text("Map: Apple Maps")
            }
        }
        .font(.custom(FontName.sansSemiBold, size: 17))
        .foregroundStyle(muted)
    }

    private var timeLine: String {
        var line = DisplayFormatting.timeOfDay(session.startTime)
        if let end = session.endTime { line += " – \(DisplayFormatting.timeOfDay(end))" }
        if let places { line += " · \(places.start) to \(places.end)" }
        return line
    }

    /// "10.6 km" with the unit smaller and muted.
    private var distance: some View {
        let parts = metrics.distance.split(separator: " ", maxSplits: 1).map(String.init)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(parts.first ?? metrics.distance)
                .font(.custom(FontName.numericSemiBold, size: 76))
                .tracking(-3)
            if parts.count > 1 {
                Text(parts[1])
                    .font(.custom(FontName.numericMedium, size: 34))
                    .foregroundStyle(muted)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private func tileView(_ title: String, value: String, unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.custom(FontName.sansSemiBold, size: 17))
                .foregroundStyle(muted)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.custom(FontName.numericSemiBold, size: 31))
                if let unit {
                    Text(unit)
                        .font(.custom(FontName.sansSemiBold, size: 18))
                        .foregroundStyle(muted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tile, in: .rect(cornerRadius: 18))
    }

    private var coverage: (label: String, isFull: Bool) {
        guard let route else { return ("No GPS coverage", false) }
        if route.coverage == .checkpoints { return ("Sparse GPS", false) }
        if !route.sections.contains(where: { $0.coordinates.count > 1 }) { return ("Too few GPS points", false) }
        return route.coverage == .partial ? ("Partial GPS coverage", false) : ("Full GPS coverage", true)
    }
}
