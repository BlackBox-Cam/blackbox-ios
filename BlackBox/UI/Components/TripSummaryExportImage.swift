import SwiftUI

/// A self-contained poster. All geometry is drawn locally from recorded sections.
struct TripSummaryExportImage: View {
    let session: Session
    let route: RecordedRoute?
    let metrics: TripExportRequest.Metrics
    let stopDurations: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Trip summary").font(.largeTitle.bold())
            Text(session.startTime.formatted(date: .complete, time: .omitted))
                .font(.title3)
            Text("Trip only")
                .font(.subheadline)
                .foregroundStyle(Palette.inkMuted)
            if let route, route.coverage != .checkpoints, route.sections.contains(where: { $0.coordinates.count > 1 }) {
                RecordedRouteDiagram(route: route, plannedRoute: nil, selected: nil) { _ in }
                    .frame(height: 260)
            }
            Text(coverageLabel)
                .font(.subheadline)
                .foregroundStyle(Palette.inkMuted)

            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 12) {
                metric("Started", session.startTime.formatted(date: .omitted, time: .shortened))
                metric("Ended", session.endTime?.formatted(date: .omitted, time: .shortened) ?? "Unavailable")
                metric("Duration", metrics.duration)
                metric("Distance", metrics.distance)
                metric("Highest speed", metrics.topSpeed)
                metric("Average speed", metrics.averageSpeed)
            }

            if !stopDurations.isEmpty {
                Text("Visited stops").font(.headline)
                ForEach(stopDurations, id: \.self) { stopDuration in
                    Text(stopDuration)
                        .font(.body)
                }
            }
        }
        .foregroundStyle(Palette.ink)
        .frame(width: 500, alignment: .leading)
        .padding(32)
        .background(Palette.surfaceRaised)
        .environment(\.colorScheme, .dark)
    }

    private var coverageLabel: String {
        guard let route else { return "GPS coverage unavailable" }
        if route.coverage == .checkpoints { return "GPS coverage: sparse checkpoints" }
        if !route.sections.contains(where: { $0.coordinates.count > 1 }) {
            return "GPS coverage: too few points to draw the route"
        }
        return route.coverage == .partial ? "GPS coverage: partial, with gaps" : "GPS coverage: recorded"
    }

    private func metric(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(Palette.inkMuted)
            Text(value).fontWeight(.semibold)
        }
        .font(.body)
    }
}
