import SwiftUI

/// "Stops" on a planned drive's summary and detail: the start, each stop in the planned order
/// with when you arrived and left (or that it was skipped), and the end.
struct TripStopReview: View {
    let plan: PlannedTrip
    let visits: [TripStopVisit]
    let tripStart: Date?
    let tripEnd: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Stops")
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("In the order you planned")
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
            }
            .padding(.horizontal, Spacing.s16)
            .padding(.top, Spacing.s10)
            .padding(.bottom, Spacing.s6)

            row(marker: .start, name: plan.start.name,
                detail: tripStart.map { "Started \(DisplayFormatting.timeOfDay($0))" } ?? "Start")

            ForEach(Array(plan.stops.enumerated()), id: \.element.id) { index, stop in
                divider
                stopRow(stop, number: index + 1)
            }

            divider
            row(marker: .end, name: plan.end.name,
                detail: tripEnd.map { "Trip stopped \(DisplayFormatting.timeOfDay($0))" } ?? "End")
        }
        .padding(.bottom, Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
    }

    private var divider: some View {
        Rectangle().fill(Palette.line).frame(height: 1)
    }

    @ViewBuilder
    private func stopRow(_ stop: PlannedTrip.Stop, number: Int) -> some View {
        if let visit = visits.first(where: { $0.id == stop.id }) {
            if visit.isSkipped {
                row(marker: .stop(number, .skipped), name: stop.endpoint.name, detail: "Not visited · skipped") {
                    InfoChip(text: "Skipped")
                }
            } else {
                let arrived = "\(visit.arrivalSource == .manual ? "Checked in" : "Arrived") \(DisplayFormatting.timeOfDay(visit.arrivalTime))"
                let left = visit.departure.map { " · left \(DisplayFormatting.timeOfDay($0))" }
                    ?? (visit.endedAt ?? tripEnd).map { " · trip ended \(DisplayFormatting.timeOfDay($0))" } ?? ""
                row(marker: .stop(number, .reached), name: stop.endpoint.name, detail: arrived + left) {
                    if let end = visit.dwellEnd ?? tripEnd {
                        InfoChip(text: Self.dwell(end.timeIntervalSince(visit.arrivalTime)), tone: .positive)
                            .accessibilityLabel("Time at stop \(Self.dwell(end.timeIntervalSince(visit.arrivalTime)))")
                    }
                }
            }
        } else {
            row(marker: .stop(number, .skipped), name: stop.endpoint.name, detail: "Not visited")
        }
    }

    private func row(
        marker: ItineraryMarker.Kind, name: String, detail: String
    ) -> some View {
        row(marker: marker, name: name, detail: detail) { EmptyView() }
    }

    private func row<Trailing: View>(
        marker: ItineraryMarker.Kind, name: String, detail: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: Spacing.s12) {
            ItineraryMarker(kind: marker)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(detail)
                    .textStyle(.label)
                    .monospacedDigit()
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    /// "9 min", or "1 h 5 min".
    private static func dwell(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded()))
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
}
